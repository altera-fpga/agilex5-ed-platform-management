#include <io.h>
#include <unistd.h>

#include "alt_types.h"
#include "altera_avalon_pio_regs.h"
#include "host_io_adapter_regs.h"
#include "irq_mapper_regs.h"
#include "system.h"

/* Target FPGA firmware: the BMC side.
 *
 * Status word on GPO, read by the testbench:
 *   bit 31       the app is running;
 *   bit 24       toggles once for each POST code the snoop delivers;
 *   bits [23:16] that POST code;
 *   bits [15:0]  the Host I/O adapter's UNMAPPED_COUNT (low 16 bits).
 *
 * IPMI KCS backend on kcs_mailbox_0 (channel 3, the AST2600 LPC register
 * layout). Probe and register use follow Linux kcs_bmc_aspeed.c; the protocol
 * state machine follows the BMC side in Linux kcs_bmc_cdev_ipmi.c. Requests
 * are answered here instead of by an IPMI stack, from these fixtures:
 *   App (NetFn 0x06) Get Device ID (0x01): a synthetic identity;
 *   App Get Self Test Results (0x04): 55 00 (no error);
 *   OEM NetFn 0x2E (request byte 0xB8), test controls:
 *     0x01  corrupt the next Get Self Test reply (its 55 becomes 54);
 *     0x02  echo the payload;
 *     0x03  delay the next reply by payload[0] | payload[1] << 8 times 10 us;
 *     0x04  payload[0] 1: hold the port 80 snoop service (a slow BMC), 0:
 *           release it;
 *     0x05  reply with the snoop's DIAG drop counts (4 bytes, little endian:
 *           channel 0 in the first two), then clear them;
 *     0x06  reply with the mailbox service's record: DR 0x0B events (2 bytes,
 *           little endian), the last DR 0x0B byte, host doorbells, the last
 *           DR 0 byte, and the mailbox's flow-control drops (2 bytes);
 *     0x07  payload[0] 1: hold the mailbox service (a slow BMC), 0: release;
 *     0x08  set the mailbox's FCR1 (flow control for DR 0-7) to payload[0];
 *     0x09  firmware IRQ payload[0] (irq_mapper_0 SW_ROUTE/SW_LEVEL): route
 *           it to IRQ payload[1] and set its level to payload[2];
 *     0x0A  the KCS host interrupt (SerIRQ, as kcs_bmc_aspeed.c sets it for
 *           channel 3): payload[0] 0 disables it, otherwise it is the IRQ
 *           (HICR5 ID3IRQX), high level.
 * Any other command answers completion code 0xC1 (invalid command).
 *
 * Super I/O (sio_config_0, docs/user/sio_config.md): publishes BMC status in
 * index 0x29 (BmcInitStatus bit 3, OobUpdateSupport bit 1: 0x0A), counts
 * BIOS-done events (index 0x21 bit 0 rising) into index 0x2B, and raises the
 * BMC-to-SIO interrupt (index 0x21 bit 4) for each.
 *
 * Port 80 snoop (lpc_snoop_0, docs/user/lpc_snoop.md): set up and serviced
 * as Linux aspeed-lpc-snoop.c does for channel 0 (port 0x80). Each code is
 * published on GPO. */
#define TARGET_ALIVE_BIT (0x1u << 31)

/* kcs_bmc_aspeed.c offsets for channel 3. */
#define LPC_HICR0 0x000u
#define LPC_HICR0_LPC3E (1u << 7)
#define LPC_HICR2 0x008u
#define LPC_HICR2_IBFIE3 (1u << 3)
#define LPC_HICR4 0x010u
#define LPC_HICR4_KCSENBL (1u << 2)
#define LPC_LADR3H 0x014u
#define LPC_LADR3L 0x018u
#define LPC_IDR3 0x02Cu
#define LPC_ODR3 0x038u
#define LPC_STR3 0x044u
#define LPC_HICR5 0x080u
#define LPC_HICR5_IRQXE3 (1u << 14)
#define LPC_HICR5_SEL3IRQX (1u << 15)
#define LPC_HICR5_IRQ3_MASK 0x00F0C000u /* ID3IRQX [23:20], SEL3, IRQXE3 */
#define KCS_HOST_PORT 0xCA2u

/* kcs_bmc_cdev_ipmi.c values. */
#define KCS_STATUS_STATE_MASK 0xC0u
#define KCS_STATUS_CMD_DAT 0x08u
#define KCS_STATUS_IBF 0x02u
#define IDLE_STATE 0u
#define READ_STATE 1u
#define WRITE_STATE 2u
#define ERROR_STATE 3u
#define KCS_CMD_GET_STATUS_ABORT 0x60u
#define KCS_CMD_WRITE_START 0x61u
#define KCS_CMD_WRITE_END 0x62u
#define KCS_CMD_READ_BYTE 0x68u
#define KCS_NO_ERROR 0x00u
#define KCS_ABORTED_BY_COMMAND 0x01u
#define KCS_ILLEGAL_CONTROL_CODE 0x02u
#define KCS_LENGTH_ERROR 0x06u
#define KCS_MSG_BUFSIZ 64u

enum phase {
    PHASE_IDLE,
    PHASE_WRITE_START,
    PHASE_WRITE_DATA,
    PHASE_WRITE_END_CMD,
    PHASE_WRITE_DONE,
    PHASE_READ,
    PHASE_ABORT_ERROR1,
    PHASE_ABORT_ERROR2,
    PHASE_ERROR
};

static enum phase phase = PHASE_IDLE;
static alt_u8 error_code = KCS_NO_ERROR;
static alt_u8 data_in[KCS_MSG_BUFSIZ];
static unsigned data_in_idx;
static alt_u8 data_out[KCS_MSG_BUFSIZ];
static unsigned data_out_idx;
static unsigned data_out_len;
static int corrupt_next_self_test;
static int snoop_hold;
static int mbox_hold;
static void mbox_report(void);
static alt_u32 snoop_take_drops(void);
static alt_u32 delay_next_10us;

static alt_u8 kcs_in(alt_u32 reg)
{
    return (alt_u8)IORD_32DIRECT(HOST_IO_SYS_0_KCS_MAILBOX_0_BASE, reg);
}

static void kcs_out(alt_u32 reg, alt_u8 value)
{
    IOWR_32DIRECT(HOST_IO_SYS_0_KCS_MAILBOX_0_BASE, reg, value);
}

static void kcs_update(alt_u32 reg, alt_u32 mask, alt_u32 value)
{
    alt_u32 v = IORD_32DIRECT(HOST_IO_SYS_0_KCS_MAILBOX_0_BASE, reg);
    IOWR_32DIRECT(HOST_IO_SYS_0_KCS_MAILBOX_0_BASE, reg, (v & ~mask) | (value & mask));
}

static void set_state(alt_u8 state)
{
    kcs_update(LPC_STR3, KCS_STATUS_STATE_MASK, (alt_u32)state << 6);
}

static void force_abort(void)
{
    set_state(ERROR_STATE);
    (void)kcs_in(LPC_IDR3);
    kcs_out(LPC_ODR3, 0);
    phase = PHASE_ERROR;
}

/* aspeed_kcs_probe(): host address, channel enable, IBF interrupt enable. */
static void kcs_probe(void)
{
    kcs_out(LPC_LADR3H, KCS_HOST_PORT >> 8);
    kcs_out(LPC_LADR3L, KCS_HOST_PORT & 0xffu);
    kcs_update(LPC_HICR0, LPC_HICR0_LPC3E, LPC_HICR0_LPC3E);
    kcs_update(LPC_HICR4, LPC_HICR4_KCSENBL, LPC_HICR4_KCSENBL);
    kcs_update(LPC_HICR2, LPC_HICR2_IBFIE3, LPC_HICR2_IBFIE3);
}

/* Build the reply to the request in data_in[0..data_in_idx). */
static void ipmi_reply(void)
{
    static const alt_u8 device_id[] = { 0x20, 0x01, 0x01, 0x00, 0x02, 0xBF, 0x00, 0x00, 0x00, 0x00, 0x00 };
    alt_u8 netfn_lun = data_in[0];
    alt_u8 cmd = data_in_idx > 1 ? data_in[1] : 0;
    unsigned i;
    data_out[0] = (alt_u8)(netfn_lun + 4u); /* response NetFn = request + 1 */
    data_out[1] = cmd;
    data_out[2] = 0x00;
    data_out_len = 3;
    if (data_in_idx < 2) {
        data_out[2] = 0xC7; /* request data length invalid */
    } else if (netfn_lun == 0x18 && cmd == 0x01) {
        for (i = 0; i < sizeof(device_id); i++) {
            data_out[data_out_len++] = device_id[i];
        }
    } else if (netfn_lun == 0x18 && cmd == 0x04) {
        data_out[data_out_len++] = corrupt_next_self_test ? 0x54 : 0x55;
        data_out[data_out_len++] = 0x00;
        corrupt_next_self_test = 0;
    } else if (netfn_lun == 0xB8 && cmd == 0x01) {
        corrupt_next_self_test = 1;
    } else if (netfn_lun == 0xB8 && cmd == 0x02) {
        /* The reply is the 3-byte header plus the payload; one that does not
         * fit is refused whole, never truncated. */
        if (data_in_idx - 2 > KCS_MSG_BUFSIZ - 3) {
            data_out[2] = 0xCA; /* cannot return the requested bytes */
        } else {
            for (i = 2; i < data_in_idx; i++) {
                data_out[data_out_len++] = data_in[i];
            }
        }
    } else if (netfn_lun == 0xB8 && cmd == 0x03 && data_in_idx >= 4) {
        delay_next_10us = data_in[2] | ((alt_u32)data_in[3] << 8);
    } else if (netfn_lun == 0xB8 && cmd == 0x04 && data_in_idx >= 3) {
        snoop_hold = data_in[2] != 0;
    } else if (netfn_lun == 0xB8 && cmd == 0x06) {
        mbox_report();
    } else if (netfn_lun == 0xB8 && cmd == 0x07 && data_in_idx >= 3) {
        mbox_hold = data_in[2] != 0;
    } else if (netfn_lun == 0xB8 && cmd == 0x08 && data_in_idx >= 3) {
        IOWR_32DIRECT(HOST_IO_SYS_0_SIO_MAILBOX_0_BASE, 0x098u, data_in[2]); /* FCR1 */
    } else if (netfn_lun == 0xB8 && cmd == 0x09 && data_in_idx >= 5 && data_in[2] < 16u) {
        alt_u32 n = data_in[2];
        alt_u32 level = IORD_32DIRECT(HOST_IO_SYS_0_IRQ_MAPPER_0_BASE, IRQ_MAPPER_CSR_SW_LEVEL_OFFSET);
        IOWR_32DIRECT(HOST_IO_SYS_0_IRQ_MAPPER_0_BASE, IRQ_MAPPER_CSR_SW_ROUTE_OFFSET + 4u * n, (1u << 8) | data_in[3]);
        level = data_in[4] ? (level | (1u << n)) : (level & ~(1u << n));
        IOWR_32DIRECT(HOST_IO_SYS_0_IRQ_MAPPER_0_BASE, IRQ_MAPPER_CSR_SW_LEVEL_OFFSET, level);
    } else if (netfn_lun == 0xB8 && cmd == 0x0A && data_in_idx >= 3) {
        alt_u32 id = data_in[2] & 0xFu;
        kcs_update(LPC_HICR5, LPC_HICR5_IRQ3_MASK, id ? ((id << 20) | LPC_HICR5_SEL3IRQX | LPC_HICR5_IRQXE3) : 0u);
    } else if (netfn_lun == 0xB8 && cmd == 0x05) {
        alt_u32 drops = snoop_take_drops();
        for (i = 0; i < 4; i++) {
            data_out[data_out_len++] = (alt_u8)(drops >> (8 * i));
        }
    } else {
        data_out[2] = 0xC1; /* invalid command */
    }
}

/* kcs_bmc_ipmi_handle_cmd() */
static void handle_cmd(void)
{
    alt_u8 cmd;
    set_state(WRITE_STATE);
    kcs_out(LPC_ODR3, 0);
    cmd = kcs_in(LPC_IDR3);
    switch (cmd) {
    case KCS_CMD_WRITE_START:
        phase = PHASE_WRITE_START;
        error_code = KCS_NO_ERROR;
        data_in_idx = 0;
        break;
    case KCS_CMD_WRITE_END:
        if (phase != PHASE_WRITE_DATA) {
            force_abort();
            break;
        }
        phase = PHASE_WRITE_END_CMD;
        break;
    case KCS_CMD_GET_STATUS_ABORT:
        if (error_code == KCS_NO_ERROR) {
            error_code = KCS_ABORTED_BY_COMMAND;
        }
        phase = PHASE_ABORT_ERROR1;
        data_in_idx = 0;
        break;
    default:
        force_abort();
        error_code = KCS_ILLEGAL_CONTROL_CODE;
        break;
    }
}

/* kcs_bmc_ipmi_handle_data() */
static void handle_data(void)
{
    alt_u8 data;
    switch (phase) {
    case PHASE_WRITE_START:
        phase = PHASE_WRITE_DATA;
        /* fall through */
    case PHASE_WRITE_DATA:
        if (data_in_idx < KCS_MSG_BUFSIZ) {
            set_state(WRITE_STATE);
            kcs_out(LPC_ODR3, 0);
            data_in[data_in_idx++] = kcs_in(LPC_IDR3);
        } else {
            force_abort();
            error_code = KCS_LENGTH_ERROR;
        }
        break;
    case PHASE_WRITE_END_CMD:
        if (data_in_idx < KCS_MSG_BUFSIZ) {
            set_state(READ_STATE);
            data_in[data_in_idx++] = kcs_in(LPC_IDR3);
            phase = PHASE_WRITE_DONE;
        } else {
            force_abort();
            error_code = KCS_LENGTH_ERROR;
        }
        break;
    case PHASE_READ:
        if (data_out_idx == data_out_len) {
            set_state(IDLE_STATE);
        }
        data = kcs_in(LPC_IDR3);
        if (data != KCS_CMD_READ_BYTE) {
            set_state(ERROR_STATE);
            kcs_out(LPC_ODR3, 0);
            break;
        }
        if (data_out_idx == data_out_len) {
            kcs_out(LPC_ODR3, 0);
            phase = PHASE_IDLE;
            break;
        }
        kcs_out(LPC_ODR3, data_out[data_out_idx++]);
        break;
    case PHASE_ABORT_ERROR1:
        set_state(READ_STATE);
        (void)kcs_in(LPC_IDR3);
        kcs_out(LPC_ODR3, error_code);
        phase = PHASE_ABORT_ERROR2;
        break;
    case PHASE_ABORT_ERROR2:
        set_state(IDLE_STATE);
        (void)kcs_in(LPC_IDR3);
        kcs_out(LPC_ODR3, 0);
        phase = PHASE_IDLE;
        break;
    default:
        force_abort();
        break;
    }
}

/* One pass of the KCS service loop (kcs_bmc_handle_event, then the IPMI
 * client's reply once a request is complete). */
static void kcs_service(void)
{
    alt_u8 status = kcs_in(LPC_STR3);
    if (status & KCS_STATUS_IBF) {
        if (status & KCS_STATUS_CMD_DAT) {
            handle_cmd();
        } else {
            handle_data();
        }
    }
    if (phase == PHASE_WRITE_DONE) {
        ipmi_reply();
        if (delay_next_10us != 0 && !(data_in[0] == 0xB8 && data_in[1] == 0x03)) {
            usleep(delay_next_10us * 10u);
            delay_next_10us = 0;
        }
        phase = PHASE_READ;
        data_out_idx = 1;
        kcs_out(LPC_ODR3, data_out[0]);
    }
}

#define SIO_HICRB 0x100u
#define SIO_HISR0 0x108u
#define SIO_HISR1 0x10Cu
#define SIO_SCR0SIO 0x170u
#define SIO_BIOS_DONE_STATUS (1u << 4) /* HISR1: index 0x21 bit 0 rose */
#define SIO_BMC_STATUS 0x0Au /* index 0x29 */

static alt_u32 bios_done_count;

/* aspeed-lpc-snoop.c offsets and bits, channel 0. */
#define SNOOP_HICR5 0x080u
#define SNOOP_HICR5_EN_SNP0W (1u << 0)
#define SNOOP_HICR5_ENINT_SNP0W (1u << 1)
#define SNOOP_HICR6 0x084u
#define SNOOP_HICR6_STR_SNP0W (1u << 0)
#define SNOOP_SNPWADR 0x090u
#define SNOOP_SNPWADR_CH0_MASK 0xffffu
#define SNOOP_SNPWDR 0x094u
#define SNOOP_HICRB 0x100u
#define SNOOP_HICRB_ENSNP0D (1u << 14)
#define SNOOP_DIAG 0x1F0u
#define POST_PORT 0x80u
#define POST_TOGGLE_BIT (1u << 24)

static alt_u32 post_word;

static void snoop_update(alt_u32 reg, alt_u32 mask, alt_u32 value)
{
    alt_u32 v = IORD_32DIRECT(HOST_IO_SYS_0_LPC_SNOOP_0_BASE, reg);
    IOWR_32DIRECT(HOST_IO_SYS_0_LPC_SNOOP_0_BASE, reg, (v & ~mask) | (value & mask));
}

/* aspeed_lpc_enable_snoop() for channel 0. */
static void snoop_probe(void)
{
    const alt_u32 en = SNOOP_HICR5_EN_SNP0W | SNOOP_HICR5_ENINT_SNP0W;
    snoop_update(SNOOP_HICR5, en, en);
    snoop_update(SNOOP_SNPWADR, SNOOP_SNPWADR_CH0_MASK, POST_PORT);
    snoop_update(SNOOP_HICRB, SNOOP_HICRB_ENSNP0D, SNOOP_HICRB_ENSNP0D);
}

/* aspeed_lpc_snoop_irq() for channel 0, polled: acknowledge, then read the
 * code the acknowledge latched. */
static void snoop_service(void)
{
    alt_u32 code;
    if (snoop_hold || !(IORD_32DIRECT(HOST_IO_SYS_0_LPC_SNOOP_0_BASE, SNOOP_HICR6) & SNOOP_HICR6_STR_SNP0W)) {
        return;
    }
    IOWR_32DIRECT(HOST_IO_SYS_0_LPC_SNOOP_0_BASE, SNOOP_HICR6, SNOOP_HICR6_STR_SNP0W);
    code = IORD_32DIRECT(HOST_IO_SYS_0_LPC_SNOOP_0_BASE, SNOOP_SNPWDR) & 0xffu;
    post_word = ((post_word ^ POST_TOGGLE_BIT) & POST_TOGGLE_BIT) | (code << 16);
}

/* Super I/O mailbox (sio_mailbox_0, docs/user/sio_mailbox.md), in the
 * aspeed-lpc-mbox register layout. mbox_probe() is the driver's
 * aspeed_mbox_config_irq(); the per-register enables are the driver change
 * the user guide describes (the stock driver leaves BIE at 0 and wakes only
 * on the host's doorbell, which the BIOS never rings):
 *   - DR 0x0B (the BIOS's 0x60B PRE-BOOT and recovery byte): each host write
 *     the BMC captures is one event (count and last byte), read through CAP
 *     so the byte always matches the status bit acknowledged;
 *   - DR 0: captured through CAP, then acknowledged through FCR2 (flow
 *     control);
 *   - the host's doorbell: the driver's read (mask, read the 32 data
 *     registers, clear RECV), answered with the driver's write: DR 0x1F =
 *     the doorbell count, then the BMC's doorbell. */
#define MBOX_DR(n) (4u * (n))
#define MBOX_STR0 0x080u
#define MBOX_BCR 0x090u
#define MBOX_BCR_RECV (1u << 7)
#define MBOX_BCR_MASK (1u << 1)
#define MBOX_BCR_SEND (1u << 0)
#define MBOX_FCR2 0x09Cu
#define MBOX_BIE0 0x0A0u
#define MBOX_DIAG 0x1F0u
/* This IP's capture register: [8] STR bit n, [7:0] DR n, and STR bit n is
 * cleared by the same read, so a host write that lands after it stays
 * pending for the next pass. */
#define MBOX_CAP(n) (0x100u + 4u * (n))
#define MBOX_CAP_PENDING (1u << 8)
#define MBOX_NOTIFY_REG 0x0Bu

static alt_u32 mbox_events;
static alt_u8 mbox_last_notify;
static alt_u8 mbox_doorbells;
static alt_u8 mbox_last_dr0;

static alt_u8 mbox_in(alt_u32 reg)
{
    return (alt_u8)IORD_32DIRECT(HOST_IO_SYS_0_SIO_MAILBOX_0_BASE, reg);
}

static void mbox_out(alt_u32 reg, alt_u32 value)
{
    IOWR_32DIRECT(HOST_IO_SYS_0_SIO_MAILBOX_0_BASE, reg, value);
}

static void mbox_probe(void)
{
    unsigned i;
    for (i = 0; i < 4; i++) {
        mbox_out(MBOX_BIE0 + 4u * i, 0x00); /* driver: BIE off */
    }
    for (i = 0; i < 4; i++) {
        mbox_out(MBOX_STR0 + 4u * i, 0xFF); /* driver: clear STR */
    }
    mbox_out(MBOX_BCR, mbox_in(MBOX_BCR) | MBOX_BCR_RECV);
    /* The extension: per-register interrupts for DR 0 and DR 0x0B. */
    mbox_out(MBOX_BIE0, 0x01);
    mbox_out(MBOX_BIE0 + 4u, 1u << (MBOX_NOTIFY_REG - 8u));
}

/* One pass of the (polled) interrupt handler. */
static void mbox_service(void)
{
    alt_u32 str;
    unsigned i;
    if (mbox_hold) {
        return;
    }
    str = IORD_32DIRECT(HOST_IO_SYS_0_SIO_MAILBOX_0_BASE, MBOX_STR0) &
          IORD_32DIRECT(HOST_IO_SYS_0_SIO_MAILBOX_0_BASE, MBOX_BIE0);
    if (str & (1u << MBOX_NOTIFY_REG)) {
        alt_u32 cap = IORD_32DIRECT(HOST_IO_SYS_0_SIO_MAILBOX_0_BASE, MBOX_CAP(MBOX_NOTIFY_REG));
        if (cap & MBOX_CAP_PENDING) {
            mbox_last_notify = (alt_u8)cap;
            mbox_events++;
        }
    }
    if (str & 1u) {
        alt_u32 cap = IORD_32DIRECT(HOST_IO_SYS_0_SIO_MAILBOX_0_BASE, MBOX_CAP(0));
        if (cap & MBOX_CAP_PENDING) {
            mbox_last_dr0 = (alt_u8)cap;
        }
        mbox_out(MBOX_FCR2, 0x01); /* acknowledge: the host may write again */
    }
    if (mbox_in(MBOX_BCR) & MBOX_BCR_RECV) {
        mbox_out(MBOX_BCR, MBOX_BCR_MASK); /* aspeed_mbox_irq() */
        for (i = 0; i < 32; i++) {
            (void)mbox_in(MBOX_DR(i)); /* aspeed_mbox_read() */
        }
        mbox_out(MBOX_BCR, MBOX_BCR_RECV);
        mbox_doorbells++;
        mbox_out(MBOX_DR(0x1F), mbox_doorbells); /* aspeed_mbox_write() */
        mbox_out(MBOX_BCR, MBOX_BCR_SEND);
    }
}

static void mbox_report(void)
{
    alt_u32 drops = IORD_32DIRECT(HOST_IO_SYS_0_SIO_MAILBOX_0_BASE, MBOX_DIAG);
    data_out[data_out_len++] = (alt_u8)mbox_events;
    data_out[data_out_len++] = (alt_u8)(mbox_events >> 8);
    data_out[data_out_len++] = mbox_last_notify;
    data_out[data_out_len++] = mbox_doorbells;
    data_out[data_out_len++] = mbox_last_dr0;
    data_out[data_out_len++] = (alt_u8)drops;
    data_out[data_out_len++] = (alt_u8)(drops >> 8);
}

/* The snoop's dropped-code counts (this IP's DIAG), then clear them. */
static alt_u32 snoop_take_drops(void)
{
    alt_u32 drops = IORD_32DIRECT(HOST_IO_SYS_0_LPC_SNOOP_0_BASE, SNOOP_DIAG);
    IOWR_32DIRECT(HOST_IO_SYS_0_LPC_SNOOP_0_BASE, SNOOP_DIAG, 0);
    return drops;
}

static void sio_publish(void)
{
    /* SCR0SIO bytes: index 0x28, 0x29, 0x2A, 0x2B. */
    IOWR_32DIRECT(HOST_IO_SYS_0_SIO_CONFIG_0_BASE, SIO_SCR0SIO,
                  0xA8u | (SIO_BMC_STATUS << 8) | ((bios_done_count & 0xffu) << 24));
}

static void sio_service(void)
{
    if (IORD_32DIRECT(HOST_IO_SYS_0_SIO_CONFIG_0_BASE, SIO_HISR1) & SIO_BIOS_DONE_STATUS) {
        IOWR_32DIRECT(HOST_IO_SYS_0_SIO_CONFIG_0_BASE, SIO_HISR1, SIO_BIOS_DONE_STATUS);
        bios_done_count++;
        sio_publish();
        IOWR_32DIRECT(HOST_IO_SYS_0_SIO_CONFIG_0_BASE, SIO_HISR0, 1);
        IOWR_32DIRECT(HOST_IO_SYS_0_SIO_CONFIG_0_BASE, SIO_HISR0, 0);
    }
}

int main(void)
{
    sio_publish();
    IOWR_32DIRECT(HOST_IO_SYS_0_SIO_CONFIG_0_BASE, SIO_HICRB, 1u << 8);
    kcs_probe();
    snoop_probe();
    mbox_probe();
    for (;;) {
        alt_u32 count = IORD_32DIRECT(HOST_IO_SYS_0_HOST_IO_ADAPTER_0_BASE, HOST_IO_ADAPTER_CSR_UNMAPPED_COUNT_OFFSET);
        IOWR_ALTERA_AVALON_PIO_DATA(GPO_BASE, TARGET_ALIVE_BIT | post_word | (count & 0xffffu));
        kcs_service();
        sio_service();
        snoop_service();
        mbox_service();
    }
    return 0;
}

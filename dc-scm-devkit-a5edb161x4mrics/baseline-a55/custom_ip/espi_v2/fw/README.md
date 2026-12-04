# eSPI Target Firmware

From the design directory, with the Quartus and Nios V tools available, run:

```sh
make target-fw-build
```

This builds the target Nios V BSP and application, then writes `target_mem.hex`
in the design directory. Design preparation also builds the image when needed.
The BSP uses the imported `target_sys` VDS and the design's Quartus project.

The application is the eSPI test firmware and provides synthetic IPMI replies;
it is not an OpenBMC-backed IPMI implementation.
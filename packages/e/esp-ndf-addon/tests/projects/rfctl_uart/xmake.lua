-- an application outside the SDK tree, built with the esp-ndf addon.
--
-- It is a copy of examples/rf/rfctl_uart: main.c, ndf_config.h, app.cfg, rfctl/main.c.
-- Its apps.json entry (and its app.cfg, when it has one) is the source of
-- the parameters below:
-- rfctl with the console on UART0 (ndf_config.h).
-- main.c is `#include "../rfctl/main.c"`, so that source sits in the rfctl/
-- subdirectory: the extra include path resolves the quoted name inside the
-- project, no dependency on the SDK's copy
-- The images must be byte-identical to the in-tree build.
--
--   export NDF_SDK_DIR=/path/to/esp-ndf-sdk
--   xmake f --board=devkit
--   xmake
--   cmp build/app.bin $NDF_SDK_DIR/examples/rf/rfctl_uart/build/app.bin
--
add_addons("esp-ndf")

includes("@addon/esp-ndf/config")

target("rfctl_uart")
    add_rules("@addon/esp-ndf/app", {
        xip = "all",
        stack1 = 4096,
        extra_includes = {"components/drivers/rf", "rfctl"},
    })
    add_files("*.c")

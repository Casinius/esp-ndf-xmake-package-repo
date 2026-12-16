-- an application outside the SDK tree, built with the esp-ndf addon.
--
-- It is a copy of examples/rf/rf_pkt (main.c, ndf_config.h and app.cfg); its
-- apps.json entry and app.cfg are the source of the parameters below
-- (xip=all, the two stack sizes, rf_banks=6, the RF include directory): the
-- images must be byte-identical to the in-tree build.
--
--   export NDF_SDK_DIR=/path/to/esp-ndf-sdk
--   xmake f --board=devkit
--   xmake
--   cmp build/app.bin $NDF_SDK_DIR/examples/rf/rf_pkt/build/app.bin
--
add_addons("esp-ndf")

includes("@addon/esp-ndf/config")

target("rf_pkt")
    add_rules("@addon/esp-ndf/app", {
        xip = "all",
        stack0 = 7168,
        stack1 = 1024,
        rf_banks = 6,
        extra_includes = {"components/drivers/rf"},
    })
    add_files("*.c")

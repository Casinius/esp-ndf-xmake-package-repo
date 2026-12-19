-- an application outside the SDK tree, built with the esp-ndf addon.
--
-- It is a copy of examples/rf_lab/rf_range: main.c.
-- Its apps.json entry (and its app.cfg, when it has one) is the source of
-- the parameters below:
-- PLL tuning range (700 MHz .. 3.4 GHz) and the RC calibration code read
-- back after init.
-- The images must be byte-identical to the in-tree build.
--
--   export NDF_SDK_DIR=/path/to/esp-ndf-sdk
--   xmake f --board=devkit
--   xmake
--   cmp build/app.bin $NDF_SDK_DIR/examples/rf_lab/rf_range/build/app.bin
--
add_addons("esp-ndf")

includes("@addon/esp-ndf/config")

target("rf_range")
    add_rules("@addon/esp-ndf/app", {
        extra_includes = {"components/drivers/rf"},
    })
    add_files("*.c")

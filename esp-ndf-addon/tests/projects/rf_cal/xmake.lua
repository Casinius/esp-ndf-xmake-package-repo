-- an application outside the SDK tree, built with the esp-ndf addon.
--
-- It is a copy of examples/rf/rf_cal: main.c, ndf_config.h, app.cfg.
-- Its apps.json entry (and its app.cfg, when it has one) is the source of
-- the parameters below:
-- the calibration store, driven by line commands (tools/rf/rf_cal_test.py).
-- The images must be byte-identical to the in-tree build.
--
--   export NDF_SDK_DIR=/path/to/esp-ndf-sdk
--   xmake f --board=devkit
--   xmake
--   cmp build/app.bin $NDF_SDK_DIR/examples/rf/rf_cal/build/app.bin
--
add_addons("esp-ndf")

includes("@addon/esp-ndf/config")

target("rf_cal")
    add_rules("@addon/esp-ndf/app", {
        stack1 = 4096,
    })
    add_files("*.c")

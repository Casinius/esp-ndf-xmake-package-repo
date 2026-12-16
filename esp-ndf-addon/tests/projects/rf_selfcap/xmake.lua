-- an application outside the SDK tree, built with the esp-ndf addon.
--
-- It is a copy of examples/rf/rf_selfcap: main.c, ndf_config.h, app.cfg.
-- Its apps.json entry (and its app.cfg, when it has one) is the source of
-- the parameters below:
-- receive while transmitting on one board (docs/RF_PAUSED.md list 2 item 5);
-- tools/rf/rf_selfcap.py.
-- The images must be byte-identical to the in-tree build.
--
--   export NDF_SDK_DIR=/path/to/esp-ndf-sdk
--   xmake f --board=devkit
--   xmake
--   cmp build/app.bin $NDF_SDK_DIR/examples/rf/rf_selfcap/build/app.bin
--
add_addons("esp-ndf")

includes("@addon/esp-ndf/config")

target("rf_selfcap")
    add_rules("@addon/esp-ndf/app", {
        xip = "all",
        stack0 = 8192,
        stack1 = 1024,
        extra_includes = {"components/drivers/rf"},
    })
    add_files("*.c")

-- an application outside the SDK tree, built with the esp-ndf addon.
--
-- It is a copy of examples/rf/rf_test: main.c.
-- Its apps.json entry (and its app.cfg, when it has one) is the source of
-- the parameters below:
-- blob-free radio: our PHY init (replay), PLL, receive with the dump engine
-- at forced gains, then DAC playback + capture together.
-- (no ndf_config.h of its own)
-- The images must be byte-identical to the in-tree build.
--
--   export NDF_SDK_DIR=/path/to/esp-ndf-sdk
--   xmake f --board=devkit
--   xmake
--   cmp build/app.bin $NDF_SDK_DIR/examples/rf/rf_test/build/app.bin
--
add_addons("esp-ndf")

includes("@addon/esp-ndf/config")

target("rf_test")
    add_rules("@addon/esp-ndf/app", {
        extra_includes = {"components/drivers/rf"},
    })
    add_files("*.c")

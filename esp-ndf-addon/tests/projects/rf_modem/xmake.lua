-- an application outside the SDK tree, built with the esp-ndf addon.
--
-- It is a copy of examples/rf_lab/rf_modem: main.c, ndf_config.h.
-- Its apps.json entry (and its app.cfg, when it has one) is the source of
-- the parameters below:
-- map the BT modem block (0x60011000) below the BLE link layer.
-- ndf_config.h puts the console on UART0 because the block is probed
-- The images must be byte-identical to the in-tree build.
--
--   export NDF_SDK_DIR=/path/to/esp-ndf-sdk
--   xmake f --board=devkit
--   xmake
--   cmp build/app.bin $NDF_SDK_DIR/examples/rf_lab/rf_modem/build/app.bin
--
add_addons("esp-ndf")

includes("@addon/esp-ndf/config")

target("rf_modem")
    add_rules("@addon/esp-ndf/app", {
        extra_includes = {"components/drivers/rf"},
    })
    add_files("*.c")

-- an application outside the SDK tree, built with the esp-ndf addon.
--
-- It is a copy of examples/bluetooth/ble_scan.  Its apps.json entry is the
-- source of the parameters below:
-- the RF include directory only, the default xip mode (lib) and the
-- default stack sizes.
-- The images must be byte-identical to the in-tree build.
--
--   export NDF_SDK_DIR=/path/to/esp-ndf-sdk
--   xmake f --board=devkit
--   xmake
--   cmp build/app.bin $NDF_SDK_DIR/examples/bluetooth/ble_scan/build/app.bin
--
add_addons("esp-ndf")

includes("@addon/esp-ndf/config")

target("ble_scan")
    add_rules("@addon/esp-ndf/app", {
        extra_includes = {"components/drivers/rf"},
    })
    add_files("*.c")

-- an application outside the SDK tree, built with the esp-ndf addon.
--
-- It is a copy of examples/bluetooth/ble_gatts_multi.  Its apps.json entry is the
-- source of the parameters below:
-- components/ble_host, xip=all, a 4 KiB core 1 stack and the RF include
-- directory.  main.c includes ../ble_gatts/main.c, so that source sits in the
-- ble_gatts/ subdirectory (the extra include path resolves the quoted name
-- inside the project: no dependency on the SDK's copy).
-- The images must be byte-identical to the in-tree build.
--
--   export NDF_SDK_DIR=/path/to/esp-ndf-sdk
--   xmake f --board=devkit
--   xmake
--   cmp build/app.bin $NDF_SDK_DIR/examples/bluetooth/ble_gatts_multi/build/app.bin
--
add_addons("esp-ndf")

includes("@addon/esp-ndf/config")

target("ble_gatts_multi")
    add_rules("@addon/esp-ndf/app", {
        components = {"ble_host"},
        xip = "all",
        stack1 = 4096,
        extra_includes = {"components/drivers/rf", "ble_gatts"},
    })
    add_files("*.c")

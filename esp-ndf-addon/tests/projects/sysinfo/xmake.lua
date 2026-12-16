-- an application outside the SDK tree, built with the esp-ndf addon.
--
-- It is a copy of examples/system/sysinfo: the images must be byte-identical
-- to the in-tree build (the same main.c, ndf_config.h and app.cfg).
--
--   export NDF_SDK_DIR=/path/to/esp-ndf-sdk
--   xmake f --board=devkit
--   xmake
--   cmp build/app.bin $NDF_SDK_DIR/examples/system/sysinfo/build/app.bin
--
add_addons("esp-ndf")

includes("@addon/esp-ndf/config")

target("sysinfo")
    add_rules("@addon/esp-ndf/app", {
        stack0 = 8192,
        stack1 = 8192,
    })
    add_files("*.c")

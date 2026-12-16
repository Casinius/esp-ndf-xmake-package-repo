-- an application outside the SDK tree, built with the esp-ndf addon.
--
-- It is a copy of examples/system/rtc_hold (a plain application: no SDK
-- component, no defs, the default stack sizes): the images must be
-- byte-identical to the in-tree build.
--
--   export NDF_SDK_DIR=/path/to/ndf-xm
--   xmake f --board=devkit
--   xmake
--   cmp build/app.bin $NDF_SDK_DIR/examples/system/rtc_hold/build/app.bin
--
add_addons("esp-ndf")

includes("@addon/esp-ndf/config")

target("rtc_hold")
    add_rules("@addon/esp-ndf/app", {})
    add_files("*.c")

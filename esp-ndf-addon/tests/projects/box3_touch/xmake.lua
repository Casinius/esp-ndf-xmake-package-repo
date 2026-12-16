-- an application outside the SDK tree, built with the esp-ndf addon.
--
-- It is a copy of examples/box3/box3_touch (a plain application: no
-- app.cfg, no ndf_config.h, no rule parameters): the images must be
-- byte-identical to the in-tree build.
--
--   export NDF_SDK_DIR=/path/to/esp-ndf-sdk
--   xmake f --board=devkit
--   xmake
--   cmp build/app.bin $NDF_SDK_DIR/examples/box3/box3_touch/build/app.bin
--
add_addons("esp-ndf")

includes("@addon/esp-ndf/config")

target("box3_touch")
    add_rules("@addon/esp-ndf/app", {})
    add_files("*.c")

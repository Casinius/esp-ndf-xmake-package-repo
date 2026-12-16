-- an application outside the SDK tree, built with the esp-ndf addon.
--
-- It is a copy of examples/system/bench.  Its apps.json entry is the
-- source of the parameters below:
-- no SDK component and no defs (bench/bench.h is an SDK include): the
-- default xip mode (lib) and the default stack sizes.
-- The images must be byte-identical to the in-tree build.
--
--   export NDF_SDK_DIR=/path/to/esp-ndf-sdk
--   xmake f --board=devkit
--   xmake
--   cmp build/app.bin $NDF_SDK_DIR/examples/system/bench/build/app.bin
--
add_addons("esp-ndf")

includes("@addon/esp-ndf/config")

target("bench")
    add_rules("@addon/esp-ndf/app", {})
    add_files("*.c")

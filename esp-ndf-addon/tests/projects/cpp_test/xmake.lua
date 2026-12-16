-- an application outside the SDK tree, built with the esp-ndf addon.
--
-- It is a copy of components/lib/test_apps/cpp_test; its apps.json entry only
-- carries `cpp: true` (the application defines its own main(), so unit_main is
-- not set): the images must be byte-identical to the in-tree build.
--
--   export NDF_SDK_DIR=/path/to/esp-ndf-sdk
--   xmake f --board=devkit
--   xmake
--   cmp build/app.bin $NDF_SDK_DIR/components/lib/test_apps/cpp_test/build/app.bin
--
add_addons("esp-ndf")

includes("@addon/esp-ndf/config")

target("cpp_test")
    add_rules("@addon/esp-ndf/app", {
        cpp = true,
    })
    add_files("*.cpp")

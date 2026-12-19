-- an application outside the SDK tree, built with the esp-ndf addon.
--
-- It is a copy of components/lib/test_apps/cpp_test; its apps.json entry only
-- carries `cpp: true` (the application defines its own main(), so unit_main is
-- not set): the images must be byte-identical to the in-tree build.
--
-- The rule parameter `cpp` is left out on purpose: the .cpp sources below must
-- enable the C++ path (components/lib/cxx/cxx.cpp + the engine's C++ flags) by
-- themselves, which is what a C++ user gets without writing anything.
--
--   export NDF_SDK_DIR=/path/to/esp-ndf-sdk
--   xmake f --board=devkit
--   xmake
--   cmp build/app.bin $NDF_SDK_DIR/components/lib/test_apps/cpp_test/build/app.bin
--
add_addons("esp-ndf")

includes("@addon/esp-ndf/config")

target("cpp_test")
    add_rules("@addon/esp-ndf/app")
    add_files("*.cpp")

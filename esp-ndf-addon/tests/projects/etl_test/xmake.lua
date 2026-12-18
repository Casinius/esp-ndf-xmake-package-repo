-- an application outside the SDK tree, built with the esp-ndf addon.
--
-- It is a copy of components/lib/test_apps/etl_test: ETL 20.49.0 containers
-- with static capacity.  There is no `cpp` rule parameter on purpose: the
-- .cpp source must enable the C++ path (components/lib/cxx/cxx.cpp, the C++
-- flags and the ETL include directory) by itself.
--
--   export NDF_SDK_DIR=/path/to/esp-ndf-sdk
--   xmake f --board=devkit
--   xmake
--   cmp build/app.bin $NDF_SDK_DIR/components/lib/test_apps/etl_test/build/app.bin
--
add_addons("esp-ndf")

includes("@addon/esp-ndf/config")

target("etl_test")
    add_rules("@addon/esp-ndf/app")
    add_files("*.cpp")

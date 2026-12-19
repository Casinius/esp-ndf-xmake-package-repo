-- the addon is installed automatically when the project is loaded
add_addons("esp-ndf")

-- the board/port/baud/xip options, the esp-ndf package (SDK, compiler,
-- esptool) and the local repository of a dev tree, see
-- "$NDF_ADDON_DIR/xmake-repo"
includes("@addon/esp-ndf/config")

target("${TARGET_NAME}")
    -- the toolchain, the SDK sources, the images and flashing.  The .cpp
    -- sources turn the C++ path on by themselves (gnu++23, the runtime in
    -- components/lib/cxx and the ETL include directory); `cpp = false` would
    -- turn it off.
    add_rules("@addon/esp-ndf/app", {
        -- xip = "all", components = {"ble_host"}, stack1 = 4096,
    })
    add_files("src/*.cpp")

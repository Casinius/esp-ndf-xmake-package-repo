-- the addon is installed automatically when the project is loaded
add_addons("esp-ndf")

-- the board/port/baud/xip options (and, from P2, the esp-ndf package)
includes("@addon/esp-ndf/config")

target("${TARGET_NAME}")
    -- the toolchain, the SDK sources, the images and flashing
    add_rules("@addon/esp-ndf/app", {
        -- xip = "all", components = {"ble_host"}, stack1 = 4096,
    })
    add_files("src/*.c")

--!esp-ndf addon
--
-- the application rule: it binds the esp-ndf toolchain, compiles the SDK
-- sources the application needs, links them with the SDK engine, assembles the
-- bootable images and flashes them with esptool, e.g.
--
--   add_addons("esp-ndf")
--   includes("@addon/esp-ndf/config")
--
--   target("myapp")
--       add_rules("@addon/esp-ndf/app", {components = {"ble_host"}, xip = "all"})
--       add_files("src/*.c")
--
--   $ xmake                  -- app.elf and the images
--   $ xmake flash            -- build, then flash (the same as install below)
--   $ xmake install          -- flash (0x0 loader, 0x1000 rtcboot, 0x2000 app, xip)
--   $ xmake monitor          -- the serial console only
--   $ xmake run              -- flash, then monitor the serial port
--
-- @note flash/monitor are project tasks defined by includes/config, not a
-- global plugin: plugin names are global, the other board addons would
-- collide with it (the same reason as esp32-devel)
--

rule("app")
    on_load(function (target)
        import("@self.private.project").configure(target)
    end)

    before_build(function (target)
        import("@self.private.project").prepare(target)
    end)

    on_link(function (target)
        import("@self.private.project").link(target)
    end)

    -- the images the ROM and the fast-boot loader need: app.bin, xip.bin,
    -- ota.bin, loader.bin, rtcboot.bin and partitions.bin
    after_build(function (target, opt)
        import("@self.private.project").images(target)
    end)

    -- flash it, e.g. `xmake install`
    on_install(function (target)
        import("@self.private.project").flash(target)
    end)

    -- flash it and then open the serial console, e.g. `xmake run`
    on_run(function (target)
        import("@self.private.project").flash(target)
        import("@self.private.project").monitor()
    end)

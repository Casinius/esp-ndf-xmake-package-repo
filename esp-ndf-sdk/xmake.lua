-- esp-ndf: the whole device build (the old make/project.mk) on xmake.
--
--   xmake                      build the application of the current directory
--   xmake f --app=<path>       select one (an apps.json path)
--   xmake b <target>           build one by target name (its path with / -> _)
--   xmake flash|monitor|partition|backtrace|menuconfig|config-doc|test|list|
--         build-all|security-test|ndf-info|clean|sync-apps
--
-- docs/BUILD.md is the contract; xmake/ndf.lua is the engine.

set_project("esp-ndf")
set_version("1.0.0")
set_xmakever("3.0.0")

-- xmake 3's build cache would rewrite the compiler command line; esp-ndf wants
-- the exact gcc invocations of the make build and its own incremental rules
set_policy("build.ccache", false)
-- the flags are esp-ndf's, never filter, map or probe them away
set_policy("check.auto_ignore_flags", false)
set_policy("check.auto_map_flags", false)
-- no plat/arch/mode sub-directory inside the object directory
set_policy("build.intermediate_directory", false)

-- configuration options (docs/BUILD.md); the defaults live in xmake/ndf.lua
option("app")
    set_showmenu(true)
    set_default("auto")
    set_description("the application to build (its path in apps.json)")
option("port")
    set_showmenu(true)
    set_default("auto")
    set_description("serial port for flash/monitor/partition")
option("xtensa")
    set_showmenu(true)
    set_default("auto")
    set_description("xtensa-esp-elf toolchain directory ($NDF_XTENSA wins)")
option("esptool")
    set_showmenu(true)
    set_default("auto")
    set_description("esptool to build the images with")
option("no-accel")
    set_showmenu(true)
    set_default("auto")
    set_values("y", "n")
    set_description("every accelerated path off; builds into build-noaccel/")
option("xip")
    set_showmenu(true)
    set_default("auto")
    set_values("off", "lib", "all")
    set_description("code from flash: off, lib, all")
option("stack0")
    set_showmenu(true)
    set_default("auto")
    set_description("core 0 stack size in bytes")
option("stack1")
    set_showmenu(true)
    set_default("auto")
    set_description("core 1 stack size in bytes")
option("flash-mode")
    set_showmenu(true)
    set_default("auto")
    set_description("image header flash mode (dio, qio, ...)")
option("flash-freq")
    set_showmenu(true)
    set_default("auto")
    set_description("image header flash frequency (80m, ...)")
option("boot-fast")
    set_showmenu(true)
    set_default("auto")
    set_values("1", "0")
    set_description("1: the ROM loads a small loader that copies the application")
option("boot-load-addr")
    set_showmenu(true)
    set_default("auto")
    set_description("flash offset of the application image when boot-fast=1")
option("xip-addr")
    set_showmenu(true)
    set_default("auto")
    set_description("flash offset of the code blob")
option("xip-size")
    set_showmenu(true)
    set_default("auto")
    set_description("size of the code blob partition")
option("ota-xip-off")
    set_showmenu(true)
    set_default("auto")
    set_description("OTA slot layout: where its code blob starts")
option("part-table-addr")
    set_showmenu(true)
    set_default("auto")
    set_description("partition table offset")
option("defs")
    set_showmenu(true)
    set_default("auto")
    set_description("extra defines for this build, e.g. \"-DNDF_X=1\"")
option("boot-trace")
    set_showmenu(true)
    set_default("auto")
    set_values("y", "n")
    set_description("NDF_BOOT_TRACE=1 in the boot loader")
option("parts")
    set_showmenu(true)
    set_default("auto")
    set_description("partition table source (default tools/partitions.csv)")

-- the engine is a module: xmake 3 project scripts cannot read files
add_moduledirs("xmake")

includes("xmake/xtensa.lua")
-- the application list (generated from apps.json; `xmake sync-apps` refreshes it)
includes("xmake/apps.lua")

local app_paths = NDF_APPS or {}
local selected = nil
do
    -- the application of the current directory, otherwise --app=<path>.
    -- xmake has already entered the project directory here, so the shell's PWD
    -- is the only trace of where xmake was started (xmake/ndf.lua looks at
    -- the real working directory again for the tasks).
    local cwd = os.getenv("PWD") or ""
    local rel = path.relative(cwd, os.projectdir())
    rel = (rel:gsub("/+$", ""))
    for _, app_path in ipairs(app_paths) do
        if app_path == rel then
            selected = app_path
        end
    end
    if not selected then
        local given = get_config("app")
        if given and given ~= "" then
            given = (tostring(given):gsub("/+$", ""))
            for _, app_path in ipairs(app_paths) do
                if app_path == given then selected = app_path end
            end
            if not selected and given ~= "" then
                -- an application missing from the generated list still builds
                selected = given
                table.insert(app_paths, 1, given)
            end
        end
    end
end

for _, app_path in ipairs(app_paths) do
    local target_name = app_path:gsub("/", "_")
    local appdir = path.join(os.projectdir(), app_path)
    target(target_name)
        set_kind("binary")
        set_toolchains("ndf-xtensa")
        set_filename("app.elf")
        set_targetdir(path.join(appdir, "build"))
        set_objectdir(path.join(appdir, "build", ".objs"))
        set_default(app_path == selected)
        on_load(function (target)
            import("ndf").configure(target, app_path, app_paths)
        end)
        before_build(function (target)
            import("ndf").prepare(target)
        end)
        on_link(function (target)
            import("ndf").link(target)
        end)
        after_build(function (target)
            import("ndf").images(target)
        end)
end

-- ---------------------------------------------------------------------------
-- tasks (they shadow the built-in actions of the same name)

task("flash")
    set_category("plugin")
    set_menu
    {
        usage = "xmake flash [--dry-run]",
        description = "build and flash the loader, the RTC boot stage, the application and the code blob",
        options =
        {
            {'d', "dry-run", "k", nil, "print the commands instead of running them"},
        }
    }
    on_run(function ()
        local option = import("core.base.option")
        import("ndf").task_flash(option.get("dry-run"))
    end)

task("monitor")
    set_category("plugin")
    set_menu
    {
        usage = "xmake monitor [--dry-run]",
        description = "serial console at 115200 on the configured port",
        options =
        {
            {'d', "dry-run", "k", nil, "print the command instead of running it"},
        }
    }
    on_run(function ()
        local option = import("core.base.option")
        import("ndf").task_monitor(option.get("dry-run"))
    end)

task("partition")
    set_category("plugin")
    set_menu
    {
        usage = "xmake partition [--dry-run]",
        description = "write the partition table",
        options =
        {
            {'d', "dry-run", "k", nil, "print the commands instead of running them"},
        }
    }
    on_run(function ()
        local option = import("core.base.option")
        import("ndf").task_partition(option.get("dry-run"))
    end)

task("clangd")
    set_category("plugin")
    set_menu
    {
        usage = "xmake clangd [--app=<path>]",
        description = "write compile_commands.json for clangd (the selected application)",
        options =
        {
            {'a', "app", "kv", nil, "the application (path in apps.json)"},
        }
    }
    on_run(function ()
        local option = import("core.base.option")
        import("ndf").task_clangd(option.get("app"))
    end)

task("backtrace")
    set_category("plugin")
    set_menu
    {
        usage = "xmake backtrace --addr=\"0x4037.. 0x4037..\"",
        description = "decode a panic backtrace with addr2line",
        options =
        {
            {'a', "addr", "kv", nil, "the addresses (or set $ADDR)"},
        }
    }
    on_run(function ()
        local option = import("core.base.option")
        import("ndf").task_backtrace(option.get("addr"))
    end)

task("menuconfig")
    set_category("plugin")
    set_menu
    {
        usage = "xmake menuconfig",
        description = "configure the application (writes ndf_config.h and app.cfg)",
        options = {}
    }
    on_run(function ()
        import("ndf").task_menuconfig()
    end)

task("config-doc")
    set_category("plugin")
    set_menu
    {
        usage = "xmake config-doc",
        description = "regenerate docs/CONFIG.md from the configuration schema",
        options = {}
    }
    on_run(function ()
        import("ndf").task_config_doc()
    end)

task("test")
    set_category("plugin")
    set_menu
    {
        usage = "xmake test",
        description = "flash, run and judge this application (tools/ndf_test.py run <app>)",
        options = {}
    }
    on_run(function ()
        import("ndf").task_test()
    end)

task("list")
    set_category("plugin")
    set_menu
    {
        usage = "xmake list [--t=<path>]",
        description = "list the applications, their kind and board (tools/ndf_test.py list)",
        options =
        {
            {'t', "t", "kv", nil, "only applications below this path (or set $T)"},
        }
    }
    on_run(function ()
        local option = import("core.base.option")
        import("ndf").task_list(option.get("t") or os.getenv("T"))
    end)

task("build-all")
    set_category("plugin")
    set_menu
    {
        usage = "xmake build-all [--path=<path>]",
        description = "build every application (tools/build_all.py)",
        options =
        {
            {'p', "path", "kv", nil, "only applications below this path"},
        }
    }
    on_run(function ()
        local option = import("core.base.option")
        local only = option.get("path")
        local paths = nil
        if only and only ~= "" then
            paths = {}
            for w in tostring(only):gmatch("%S+") do table.insert(paths, w) end
        end
        import("ndf").task_build_all(paths)
    end)

task("security-test")
    set_category("plugin")
    set_menu
    {
        usage = "xmake security-test [--rounds=<n>]",
        description = "host fuzzers, the OTA signature check and the power-cut test (tools/security_test.sh)",
        options =
        {
            {'r', "rounds", "kv", nil, "rounds scale"},
        }
    }
    on_run(function ()
        local option = import("core.base.option")
        import("ndf").task_security_test(option.get("rounds"))
    end)

task("ndf-info")
    set_category("plugin")
    set_menu
    {
        usage = "xmake ndf-info",
        description = "print the effective TEST_* keys of this application",
        options = {}
    }
    on_run(function ()
        import("ndf").task_ndf_info()
    end)

task("clean")
    set_category("plugin")
    set_menu
    {
        usage = "xmake clean",
        description = "remove this application's build folder (build and build-noaccel)",
        options = {}
    }
    on_run(function ()
        import("ndf").task_clean()
    end)

task("sync-apps")
    set_category("plugin")
    set_menu
    {
        usage = "xmake sync-apps",
        description = "regenerate xmake/apps.lua from apps.json",
        options = {}
    }
    on_run(function ()
        import("ndf").task_sync_apps()
    end)

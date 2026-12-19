--!esp-ndf addon
--
-- the build options of an esp-ndf project and the SDK package binding:
--
--   add_addons("esp-ndf")
--   includes("@addon/esp-ndf/config")
--
--   $ xmake f --board=devkit [--xip=all] [--stack0=16384] [--port=/dev/ttyUSB0]
--
-- The rule parameters of `add_rules("@addon/esp-ndf/app", {...})` are the
-- per-target settings; these options are the build-wide overrides, exactly
-- like the in-tree `xmake f` options.
--

option("board")
    set_default("devkit")
    set_showmenu(true)
    set_values("devkit", "box3")
    set_description("Set the target esp-ndf board.")
option_end()

option("chip")
    set_default("esp32s3")
    set_showmenu(true)
    set_values("esp32s3")
    set_description("Set the target chip (the esp-ndf SDK builds esp32s3).")
option_end()

option("xip")
    set_default("auto")
    set_showmenu(true)
    set_values("off", "lib", "all")
    set_description("Code from flash: off, lib (the libraries), all (also the app).")
option_end()

option("stack0")
    set_default("auto")
    set_showmenu(true)
    set_description("Core 0 stack size in bytes.")
option_end()

option("stack1")
    set_default("auto")
    set_showmenu(true)
    set_description("Core 1 stack size in bytes.")
option_end()

option("no-accel")
    set_default("auto")
    set_showmenu(true)
    set_values("y", "n")
    set_description("Every accelerated path off; builds into build-noaccel/.")
option_end()

option("port")
    set_default("auto")
    set_showmenu(true)
    set_description("Serial port for flash/monitor, auto-detected when not set.")
option_end()

option("baud")
    set_default("460800")
    set_showmenu(true)
    set_description("Baud rate for flashing.")
option_end()

option("monitor_baud")
    set_default("115200")
    set_showmenu(true)
    set_description("Baud rate of the serial monitor, e.g. xmake run.")
option_end()

option("xtensa")
    set_default("auto")
    set_showmenu(true)
    set_description("xtensa-esp32s3-elf toolchain directory ($NDF_XTENSA wins).")
option_end()

option("esptool")
    set_default("auto")
    set_showmenu(true)
    set_description("esptool to build the images and flash with.")
option_end()

option("sdk_dir")
    set_default("auto")
    set_showmenu(true)
    set_description("The esp-ndf-sdk tree ($NDF_SDK_DIR wins).")
option_end()

option("dry-run")
    set_default("n")
    set_showmenu(true)
    set_values("y", "n")
    set_description("Print the esptool flash/monitor commands instead of running them.")
option_end()

-- @note the build policies (no ccache, keep the exact gcc flags, no
-- plat/arch/mode object directory) are set on the target by the app rule:
-- xmake ignores project-scope set_policy() inside an addon include.

-- it is always a cross-compilation to the ESP32-S3
set_defaultplat("cross")
set_defaultarchs("cross|xtensa")

-- the SDK and the cross toolchain come from the esp-ndf package, the same way
-- esp32-devel binds the esp-idf toolchain:
--
--   esp-ndf (toolchain) -> xtensa-esp-elf, esptool, esp-ndf-sdk
--
-- The rule hands the package to the toolchain (`{packages = "esp-ndf"}`) and
-- resolves $NDF_SDK_DIR / $NDF_GCC_PREFIX from it, so a project needs no
-- environment variable at all.  In the release the package comes from
-- xmake-repo; a dev tree registers its local repository first.
local addondir = os.getenv("NDF_ADDON_DIR")
if addondir and addondir ~= "" then
    local reporoot = path.absolute(path.join(addondir, ".."))
    if os.isdir(path.join(reporoot, "packages")) then
        add_repositories("esp-ndf-local " .. reporoot)
    end
end

add_requires("esp-ndf")

-- ---------------------------------------------------------------------------
-- project tasks: `xmake flash` and `xmake monitor`
--
-- They are defined here, in the include a project loads, and not as a global
-- plugin: a plugin name is global and the other board addons would collide
-- with it.  The SDK's own tree defines its flash/monitor tasks the same way.
-- A project that does not include this file does not get them.
--
-- @note xmake 3.1 refuses a task without a category and a menu, hence
-- set_category("plugin") + set_menu{}.

task("flash")
    set_category("plugin")
    set_menu
    {
        usage = "xmake flash [--dry-run] [--port=<dev>] [--baud=<rate>]",
        description = "build, then flash the loader, the RTC boot stage, the application, the code blob and the partitions",
        options =
        {
            {'d', "dry-run", "k",  nil, "print the commands instead of running them"},
            {'p', "port",     "kv", nil, "serial port (default: the --port option or boards.json)"},
            {'b', "baud",     "kv", nil, "flashing baud rate (default: the --baud option)"},
        }
    }
    on_run(function ()
        local option = import("core.base.option")
        import("@self.private.project").task_flash({
            dry_run = option.get("dry-run"),
            port    = option.get("port"),
            baud    = option.get("baud"),
        })
    end)

task("monitor")
    set_category("plugin")
    set_menu
    {
        usage = "xmake monitor [--dry-run] [--port=<dev>] [--monitor_baud=<rate>]",
        description = "open the serial console on the configured port",
        options =
        {
            {'d', "dry-run",     "k",  nil, "print the command instead of running it"},
            {'p', "port",        "kv", nil, "serial port (default: the --port option or boards.json)"},
            {'m', "monitor_baud", "kv", nil, "monitor baud rate (default: the --monitor_baud option)"},
        }
    }
    on_run(function ()
        local option = import("core.base.option")
        import("@self.private.project").task_monitor({
            dry_run      = option.get("dry-run"),
            port         = option.get("port"),
            monitor_baud = option.get("monitor_baud"),
        })
    end)

task("clangd")
    set_category("plugin")
    set_menu
    {
        usage = "xmake clangd",
        description = "write compile_commands.json for the editor (clangd)",
        options = {}
    }
    on_run(function ()
        import("@self.private.project").task_clangd()
    end)

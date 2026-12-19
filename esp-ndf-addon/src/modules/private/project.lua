--!esp-ndf addon
--
-- resolve the configuration of the current target and drive the SDK engine
--
-- The rule parameters are the fields of an apps.json entry (components, xip,
-- stack0/stack1, defs, extra_includes, rf_banks, parts, unit_main, cpp), the
-- xmake f options are the build switches (board, xip, stack0/stack1,
-- no-accel, ...), and <project>/app.cfg
-- is the menuconfig file the tree also reads.  The SDK engine
-- (xmake/engine.lua of the SDK tree) builds the target from the resolved
-- table, so an external project and the in-tree build share the same code.
--
-- The SDK tree itself comes from the esp-ndf-sdk xmake package (the dependency
-- of the esp-ndf package the project requires), so no environment variable is
-- needed; --sdk_dir and $NDF_SDK_DIR are explicit overrides.
--
-- @file        project.lua
--

local config = import("core.project.config")
local addon = import("core.package.addon")
local project = import("core.project.project")

local board = import("@self.private.board")
local xtensa = import("@self.private.xtensa")

local RULENAME = "@addon/esp-ndf/app"

local function ws(s)
    return (tostring(s == nil and "" or s):gsub("^%s+", ""):gsub("%s+$", ""))
end

local function unset(v)
    return v == nil or v == "" or v == "auto"
end

local function truthy(v)
    if v == true then return true end
    if v == nil or v == false then return false end
    v = ws(tostring(v):lower())
    return v == "y" or v == "1" or v == "yes" or v == "true" or v == "on"
end

-- The C++ path (components/lib/cxx/cxx.cpp and the engine's C++ flags):
-- `cpp = true` forces it, `cpp = false` turns it off, and without the parameter
-- it follows the target's own sources — .cpp, .cc or .cxx enable it, exactly
-- what the in-tree engine does for an apps.json entry with "cpp": true.
local function cpp_of(target, given)
    if given ~= nil then return truthy(given) end
    for _, src in ipairs(target:sourcefiles()) do
        local ext = path.extension(src)
        if ext == ".cpp" or ext == ".cc" or ext == ".cxx" then return true end
    end
    return false
end

-- the esp-ndf package of this project, nil until the project requires it
local function required()
    return project.required_package("esp-ndf")
end

-- the SDK tree as the esp-ndf-sdk package installed it: the package exports
-- NDF_SDK_DIR, and xmake exports it through esp-ndf (its library dependency),
-- so the value always belongs to this project
local function packagedir()
    local pkg = required()
    if not pkg then return nil end
    for _, dir in ipairs(table.wrap((pkg:envs() or {}).NDF_SDK_DIR)) do
        if dir and dir ~= "" and os.isfile(path.join(dir, "xmake/ndf.lua"))
                and os.isdir(path.join(dir, "components")) then
            return dir
        end
    end
    return nil
end

-- the SDK tree, in this order:
--   1. `xmake f --sdk_dir=<dir>`
--   2. `$NDF_SDK_DIR`
--   3. the esp-ndf-sdk package (the normal case, no variable needed)
--   4. the tree which contains the project, when working inside the esp-ndf
--      repository (the SDK is the `esp-ndf-sdk/` directory, the sibling of
--      `esp-ndf-addon/`)
function sdkdir()
    local given = config.get("sdk_dir")
    if not unset(given) then return path.absolute(given) end

    given = os.getenv("NDF_SDK_DIR")
    if not unset(given) then return path.absolute(given) end

    given = packagedir()
    if not unset(given) then return path.absolute(given) end

    local function issdk(dir)
        return os.isfile(path.join(dir, "xmake/ndf.lua")) and os.isdir(path.join(dir, "components"))
    end

    local function search(start)
        local dir = path.absolute(start)
        while dir and dir ~= "" do
            if issdk(dir) then return dir end
            -- the repository layout: <root>/esp-ndf-sdk and <root>/esp-ndf-addon
            local child = path.join(dir, "esp-ndf-sdk")
            if issdk(child) then return child end
            local sibling = path.join(path.directory(dir), "esp-ndf-sdk")
            if issdk(sibling) then return sibling end
            local parent = path.directory(dir)
            if not parent or parent == dir then break end
            dir = parent
        end
    end

    return search(os.projectdir()) or search(os.scriptdir()) or
        raise("esp-ndf: cannot find the SDK: install the esp-ndf package (xmake addon --install esp-ndf), " ..
              "or pass --sdk_dir=<esp-ndf-sdk tree>")
end

-- import the SDK engine of the current SDK tree
local function engine()
    return import("engine", {rootdir = path.join(sdkdir(), "xmake")})
end

local function params(target)
    return target:extraconf("rules", RULENAME) or {}
end

-- configure the target: bind the addon toolchain and hand the configuration
-- to the SDK engine
function configure(target)
    local addonname = addon.owner()
    assert(addonname, "the esp-ndf application rule is not in an addon!")
    local toolchainname = "@addon/" .. addonname .. "/ndf"
    target:set("toolchains", toolchainname)
    -- the P2 esp-ndf package provides the SDK and the cross toolchain; until
    -- it is installed the toolchain falls back to $NDF_SDK_DIR and the local
    -- xtensa installation, @see private/toolchain.lua
    target:extraconf_set("toolchains", toolchainname, {packages = "esp-ndf"})

    local boardname, boardinfo = board.current()
    local p = params(target)
    local sdk = sdkdir()

    engine().configure(target, {
        dir        = os.projectdir(),
        sdk_dir    = sdk,
        bindir     = xtensa.bindir(),
        esptool    = xtensa.esptool(),
        board      = boardname,
        components = p.components,
        xip        = p.xip,
        stack0     = p.stack0,
        stack1     = p.stack1,
        defs       = p.defs,
        extra_includes = p.extra_includes,
        unit_main  = p.unit_main,
        cpp        = cpp_of(target, p.cpp),
        flash_mode = p.flash_mode or boardinfo.flash_mode,
        flash_freq = p.flash_freq or boardinfo.flash_freq,
        xip_addr   = p.xip_addr,
        xip_size   = p.xip_size,
        boot_fast  = p.boot_fast,
        boot_load_addr = p.boot_load_addr,
        ota_xip_off = p.ota_xip_off,
        part_table_addr = p.part_table_addr,
        rf_banks   = p.rf_banks,
        parts      = p.parts,
        boot_trace = p.boot_trace,
        no_accel   = p.no_accel,
    })
end

function prepare(target)
    return engine().prepare(target)
end

function link(target)
    return engine().link(target)
end

function images(target)
    return engine().images(target)
end

-- print the esptool command, or run it (never both: a dry run must not touch
-- the board)
local function truthy(v)
    if v == true then return true end
    if v == nil or v == false then return false end
    v = ws(tostring(v):lower())
    return v == "y" or v == "1" or v == "yes" or v == "true" or v == "on"
end

local function config_dry_run()
    local dry = config.get("dry-run")
    if dry == nil then dry = config.get("dry_run") end
    if dry ~= nil then return truthy(dry) end
    return truthy(os.getenv("NDF_DRY_RUN"))
end

-- the dry-run switch of one call: an explicit value wins over the configuration
local function want_dry(v)
    if v == nil then return config_dry_run() end
    return truthy(v)
end

-- flash the target like `xmake install`
function flash(target, opt)
    opt = opt or {}
    if not opt.port then
        opt.port = config.get("port") or board.default_port(sdkdir())
    end
    if not opt.baud then
        opt.baud = config.get("baud")
    end
    local esp, argv = engine().flash_argv(target, opt)
    assert(esp, "esptool not found: install the esptool xmake package, or set $NDF_ESPTOOL")
    if want_dry(opt.dry_run) then
        print(esp .. " " .. table.concat(argv, " "))
        return
    end
    cprint("${bright}flashing %s ..", target:name())
    os.vexecv(esp, argv)
    cprint("${color.success}flash ok!")
end

-- the serial console, `xmake run` after flashing
--
-- opt.port / opt.baud override the configuration (the `xmake monitor` task
-- passes its own --port / --monitor_baud), opt.dry_run prints the command.
-- The serial-tools console has no dry run, so a dry run always prints the
-- portable pyserial command instead of opening the port.
function monitor(opt)
    opt = opt or {}
    local port = opt.port or config.get("port") or board.default_port(sdkdir())
    local baud = opt.baud or config.get("monitor_baud") or "115200"
    local dry = want_dry(opt.dry_run)
    local argv = {"-m", "serial.tools.miniterm", tostring(port or ""), tostring(baud)}
    if dry then
        print("python3 " .. table.concat(argv, " "))
        return
    end
    -- the serial module comes from the serial-tools addon; fall back to the
    -- pyserial console when it is not installed
    local serial = try { function () return import("@addon.serial-tools.serial") end }
    if serial then
        serial.monitor(port, {baud = baud})
        return
    end
    os.execv("python3", argv)
end

-- the flash command of a dry run, for `xmake install --dry-run`-style tests
function flash_dry(target)
    flash(target, {dry_run = true})
end

-- the target `xmake flash` / `xmake monitor` act on: the only target, or the
-- first default and enabled one (the same target `xmake` builds)
local function default_target()
    local proj = import("core.project.project")
    local targets = proj.ordertargets()
    if #targets == 1 then return targets[1] end
    for _, t in ipairs(targets) do
        if t:is_default() and t:is_enabled() then return t end
    end
    return targets[1]
end

-- build the target first, exactly like the in-tree `xmake flash` does
-- (os.programfile() is this xmake), then flash it
local function build(target, dry)
    local argv = {"b", target:name()}
    if dry then
        print("xmake " .. table.concat(argv, " "))
    end
    local ok = os.execv(os.programfile(), argv)
    if ok ~= 0 then
        raise("esp-ndf: the build failed (exit %s), not flashing", tostring(ok))
    end
end

-- `xmake flash`: build, then the esptool write_flash of `xmake install`
function task_flash(opt)
    opt = opt or {}
    -- a task does not get the project configuration loaded for it (unlike
    -- install/run), so read xmake.conf first for --baud/--port/boards.json
    config.load()
    local target = default_target()
    assert(target, "esp-ndf: no target to flash")
    local dry = want_dry(opt.dry_run)
    build(target, dry)
    flash(target, {dry_run = dry, port = opt.port, baud = opt.baud})
end

-- `xmake monitor`: the serial console only, no flashing
function task_monitor(opt)
    opt = opt or {}
    config.load()
    monitor({dry_run = opt.dry_run, port = opt.port, baud = opt.monitor_baud or opt.baud})
end

-- `xmake clangd`: write compile_commands.json for the editor (clangd)
function task_clangd()
    config.load()
    local target = default_target()
    assert(target, "esp-ndf: no target to write compile_commands.json for")
    assert(target:rule(RULENAME),
        "esp-ndf: %s is not an esp-ndf application (missing the %s rule): " ..
        "add add_rules(\"@addon/esp-ndf/app\") to its target",
        target:name(), RULENAME)
    engine().clangd(target)
end

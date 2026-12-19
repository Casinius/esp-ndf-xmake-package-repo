-- esp-ndf on xmake: the engine (xmake/project.mk in Lua).
--
-- Loaded with import("ndf") from the target and task scripts in xmake.lua, so it
-- can use io/os/import (xmake 3 does not allow any of that while xmake.lua is
-- being read).
--
-- Every application in apps.json is an xmake target named after its "target"
-- field.  One build of one application (<out> = <app>/build, or
-- <app>/build-noaccel with --no-accel=y) lays out:
--
--   <out>/ndf/<path>.o      SDK objects           (the old $(OUT)/ndf/...)
--   <out>/app/<name>.o      application objects   (the old $(OUT)/app/...)
--   <out>/app.elf app.map link.ld app.bin xip.bin ota.bin loader.bin rtcboot.bin
--
-- xmake keeps the objects in <out>/.objs/<target>/; <out>/ndf and <out>/app
-- are links to the two halves of that directory, because the linker script
-- picks the XIP sections by object path (components/soc/esp32s3/link.ld.in
-- matches *build?ndf?components?lib?math.c.o).

local json = import("core.base.json")
local option = import("core.base.option")
local config = import("core.project.config")

-- the SDK root (sources, includes, link.ld.in, tools).  The in-tree build uses
-- the project directory; an external project points it at $NDF_SDK_DIR through
-- the addon, @see engine_configure() below.
local ROOT = os.projectdir()
-- the project being built (the same as ROOT in-tree, the external project dir
-- for an addon build); the compiler works relative to this directory
local PROJECTDIR = os.projectdir()
local HERE = os.scriptdir()
local C = path.join(ROOT, "components")
local SOC = "esp32s3"
local ARCH = "xtensa"
local PREFIX = "xtensa-" .. SOC .. "-elf-"

local registry_cache
local contexts = {}
local checked

-- set the SDK root of an external build (the addon rule calls this)
--
-- @param dir the SDK tree, i.e. the directory which contains components/ and xmake/
function set_sdkdir(dir)
    if not dir or tostring(dir) == "" then return end
    ROOT = path.absolute(dir)
    C = path.join(ROOT, "components")
end

-- get the SDK root of this build
function sdkdir()
    return ROOT
end

-- ---------------------------------------------------------------------------
-- small helpers

local function ws(s)
    return (tostring(s == nil and "" or s):gsub("^%s+", ""):gsub("%s+$", ""))
end

local function words(s)
    local out = {}
    for w in tostring(s or ""):gmatch("%S+") do table.insert(out, w) end
    return out
end

-- make's $(filter 1,...): the value, split into words, contains "1"
local function is_one(s)
    for _, w in ipairs(words(s)) do
        if w == "1" then return true end
    end
    return false
end

local function truthy(v)
    if v == true then return true end
    if v == nil or v == false then return false end
    v = ws(tostring(v):lower())
    return v == "y" or v == "1" or v == "yes" or v == "true" or v == "on"
end

local function num(s)
    s = ws(s)
    local v = s:match("^0[xX](%x+)$")
    if v then return tonumber(v, 16) end
    return tonumber(s) or 0
end

-- xmake stores "auto" for an option it checked and left unset
local function unset(v)
    if v == nil or v == "" or v == false then return true end
    v = tostring(v)
    return v == "auto"
end

-- a command-line value now, else the one xmake f stored
local function opt(name)
    local v = option.get(name)
    if unset(v) then v = config.get(name) end
    if unset(v) then return nil end
    return tostring(v)
end

local function mtime(file)
    return os.isfile(file) and os.mtime(file) or 0
end

-- io.readfile() raises on a missing file, and it decodes text unless it is
-- told not to: these files are raw binary (app.bin, xip.bin, the loader blobs)
local function readfile(file)
    if os.isfile(file) then return io.readfile(file, {encoding = "binary"}) end
    return nil
end

local function writefile(file, content)
    return io.writefile(file, content, {encoding = "binary"})
end

-- make's "target: prerequisites": rebuild when an input is newer
local function out_of_date(out, inputs)
    local om = mtime(out)
    if om == 0 then return true end
    for _, input in ipairs(inputs) do
        if mtime(input) > om then return true end
    end
    return false
end

local function write_if_changed(file, content)
    if readfile(file) == content then return false end
    os.mkdir(path.directory(file))
    writefile(file, content)
    return true
end

local function force_link(src, dst)
    if os.isfile(dst) or os.isdir(dst) then os.tryrm(dst) end
    os.mkdir(path.directory(dst))
    os.ln(src, dst)               -- raises on failure
    if not (os.isfile(dst) or os.isdir(dst)) then
        raise("cannot link %s -> %s", dst, src)
    end
end

-- ---------------------------------------------------------------------------
-- the registry (apps.json) and boards.json

local function read_json(name)
    local data = readfile(path.join(ROOT, name))
    if not data then
        raise("%s is missing (esp-ndf keeps every application in apps.json)", name)
    end
    return json.decode(data)
end

local function registry()
    if not registry_cache then
        registry_cache = {list = read_json("apps.json").apps or {}, by_path = {}}
        for _, app in ipairs(registry_cache.list) do
            registry_cache.by_path[app.path] = app
        end
    end
    return registry_cache
end

-- --app / $PORT / the toolchain / esptool

function toolchain_root()
    local root = os.getenv("NDF_XTENSA")
    if not root or root == "" then root = opt("xtensa") end
    if not root or root == "" then
        root = path.join(os.getenv("HOME"),
            ".espressif/tools/xtensa-esp-elf/esp-15.2.0_20251204/xtensa-esp-elf")
    end
    return root
end

local function tool(name)
    return path.join(toolchain_root(), "bin", PREFIX .. name)
end

function esptool()
    local given = opt("esptool")
    if given then return given end
    local env = os.getenv("NDF_ESPTOOL")
    if env and env ~= "" then return env end
    for _, dir in ipairs(path.splitenv(os.getenv("PATH") or "")) do
        for _, name in ipairs({"esptool", "esptool.py"}) do
            local p = path.join(dir, name)
            if os.isfile(p) then return p end
        end
    end
    local found = os.files(path.join(os.getenv("HOME"), ".xmake/packages/e/esptool/*/*/bin/esptool"))
    if found and #found > 0 then
        table.sort(found)
        return found[#found]
    end
    raise("esptool not found: set $NDF_ESPTOOL, put esptool on PATH, or install the xmake esptool package")
end

function port()
    local p = opt("port")
    if p then return p end
    p = os.getenv("PORT")
    if p and p ~= "" then return p end
    local board = read_json("boards.json").devkit
    if not board then
        raise("no serial port: pass --port=<dev> (boards.json has no devkit)")
    end
    return board
end

-- ---------------------------------------------------------------------------
-- configuration: project defaults < apps.json < <app>/app.cfg < xmake f options

local DEFAULTS = {
    flash_mode = "dio", flash_freq = "80m",
    stack0 = "16384", stack1 = "16384",
    part_table_addr = "0x80000", ota_xip_off = "0x80000",
    boot_fast = "1", boot_load_addr = "0x2000",
    xip = "lib", xip_addr = "0x300000", xip_size = "0x100000",
    rf_banks = "7",                     -- SRAM banks the RF dump engine may select: bit0..2 = banks 0..2, default all
}

local JSON_KEYS = {
    "xip", "stack0", "stack1", "flash_mode", "flash_freq", "boot_fast",
    "boot_load_addr", "xip_addr", "xip_size", "ota_xip_off", "part_table_addr",
    "rf_banks",
}

-- app.cfg keys are the old app.mk names
local CFG_KEYS = {
    FLASH_MODE = "flash_mode", FLASH_FREQ = "flash_freq",
    STACK0_SIZE = "stack0", STACK1_SIZE = "stack1",
    PART_TABLE_ADDR = "part_table_addr", OTA_XIP_OFF = "ota_xip_off",
    BOOT_FAST = "boot_fast", BOOT_LOAD_ADDR = "boot_load_addr",
    XIP = "xip", XIP_ADDR = "xip_addr", XIP_SIZE = "xip_size",
    RF_BANKS = "rf_banks",
}

-- the SRAM banks the baseband dump engine can select (rf_dump.h): bank b starts at RF_BANK0 + 0x10000 * b
local RF_BANK0 = 0x3FCB0000
local RF_BANK_COUNT = 3

-- lowest bank selected by the rf_banks mask, or 0 if the mask is 0: the linker script reserves from there
local function rf_low(cfg)
    local mask = tonumber(ws(cfg.rf_banks)) or 7
    for b = 0, RF_BANK_COUNT - 1 do
        if math.floor(mask / 2 ^ b) % 2 >= 1 then
            return string.format("0x%X", RF_BANK0 + 0x10000 * b)
        end
    end
    return "0"
end

local OPT_KEYS = {
    ["xip"] = "xip", ["stack0"] = "stack0", ["stack1"] = "stack1",
    ["flash-mode"] = "flash_mode", ["flash-freq"] = "flash_freq",
    ["boot-fast"] = "boot_fast", ["boot-load-addr"] = "boot_load_addr",
    ["xip-addr"] = "xip_addr", ["xip-size"] = "xip_size",
    ["ota-xip-off"] = "ota_xip_off", ["part-table-addr"] = "part_table_addr",
}

local function cfg_lines(dir)
    local lines = {}
    local data = readfile(path.join(dir, "app.cfg"))
    if not data then return lines end
    for raw in data:gmatch("[^\n]+") do
        local line = raw:gsub("#.*$", "")
        local key, op, value = line:match("^%s*([A-Za-z_][A-Za-z0-9_]*)%s*(%??=)%s*(.-)%s*$")
        if key then
            table.insert(lines, {key = key, optional = op == "?=", value = value})
        end
    end
    return lines
end

-- apply <dir>/app.cfg; a `?=` line only fills a value which was not given by
-- apps.json or the rule parameters (from_param[key] == true)
local function apply_cfg_lines(cfg, lines, from_param)
    for _, line in ipairs(lines) do
        local key = CFG_KEYS[line.key]
        if key then
            if not (line.optional and from_param[key]) then cfg[key] = line.value end
        elseif line.key == "DEFS" then
            if not (line.optional and #cfg.defs > 0) then cfg.defs = words(line.value) end
        elseif line.key == "COMPONENTS" then
            if not (line.optional and #cfg.components > 0) then cfg.components = words(line.value) end
        elseif line.key == "EXTRA_INCLUDES" then
            if not (line.optional and #cfg.extra_includes > 0) then cfg.extra_includes = words(line.value) end
        elseif line.key == "UNIT_MAIN" then
            cfg.unit_main = is_one(line.value)
        elseif line.key == "BOOT_TRACE" then
            cfg.boot_trace = is_one(line.value) or truthy(line.value)
        elseif line.key == "PARTS" then
            cfg.parts = line.value
        end
    end
end

-- the xmake f options are the last word, they override apps.json/app.cfg
local function apply_build_options(cfg)
    for name, key in pairs(OPT_KEYS) do
        local v = opt(name)
        if v then cfg[key] = v end
    end
    local defs = opt("defs")
    if defs then
        for _, w in ipairs(words(defs)) do table.insert(cfg.defs, w) end
    end
    local bt = opt("boot-trace")
    if bt then cfg.boot_trace = truthy(bt) end
    local parts = opt("parts")
    if parts then cfg.parts = parts end
    cfg.no_accel = truthy(opt("no-accel"))
end

local function finalize_cfg(cfg)
    local xip = ws(cfg.xip)
    if xip == "off" then
        cfg.xip_num = "0"
    elseif xip == "all" then
        cfg.xip_num = "2"
    else
        cfg.xip_num = "1"
    end
    local bank_mask = tonumber(ws(cfg.rf_banks))
    if not bank_mask or bank_mask < 0 or bank_mask >= 2 ^ RF_BANK_COUNT or bank_mask ~= math.floor(bank_mask) then
        raise("%s: rf_banks must be an integer bitmask 0..%d (bit0..bit2 = banks 0..2), got %q",
              cfg.label or cfg.dir, 2 ^ RF_BANK_COUNT - 1, tostring(cfg.rf_banks))
    end
    cfg.rf_banks = string.format("%d", bank_mask)
    cfg.load_at = is_one(cfg.boot_fast) and ws(cfg.boot_load_addr) or "0"
    cfg.boot_fast_num = cfg.load_at ~= "0" and "1" or "0"
    cfg.out = path.join(cfg.dir, cfg.no_accel and "build-noaccel" or "build")
    return cfg
end

-- the defaults of a fresh cfg table (shared by apps.json and the addon)
local function new_cfg(dir)
    local cfg = {}
    for k, v in pairs(DEFAULTS) do cfg[k] = v end
    cfg.defs, cfg.extra_includes, cfg.components = {}, {}, {}
    cfg.unit_main, cfg.cpp, cfg.boot_trace = false, false, false
    cfg.parts = nil
    cfg.dir = dir
    return cfg
end

local function cfg_of(app)
    local cfg = new_cfg(path.join(ROOT, app.path))
    cfg.label = app.path

    local from_json = {}
    for _, key in ipairs(JSON_KEYS) do
        if app[key] ~= nil then
            cfg[key] = tostring(app[key])
            from_json[key] = true
        end
    end
    for _, d in ipairs(app.defs or {}) do table.insert(cfg.defs, tostring(d)) end
    for _, inc in ipairs(app.extra_includes or {}) do table.insert(cfg.extra_includes, tostring(inc)) end
    for _, c in ipairs(app.components or {}) do table.insert(cfg.components, tostring(c)) end
    if app.unit_main then cfg.unit_main = true end
    if app.cpp then cfg.cpp = true end

    apply_cfg_lines(cfg, cfg_lines(cfg.dir), from_json)
    apply_build_options(cfg)
    return finalize_cfg(cfg)
end

-- ---------------------------------------------------------------------------
-- sources, in the order make listed them

local function glob(pattern)
    local files = os.files(pattern)
    table.sort(files)
    local out = {}
    for _, file in ipairs(files) do
        table.insert(out, path.relative(file, ROOT))
    end
    return out
end

-- the top-level source names of an application, e.g. {"main.c"}
local function app_sources(cfg, ext)
    local files = os.files(path.join(cfg.dir, "*." .. ext))
    table.sort(files)
    local out = {}
    for _, file in ipairs(files) do
        table.insert(out, path.filename(file))
    end
    return out
end

local function app_source_list(cfg)
    local out = {}
    for _, ext in ipairs({"c", "S", "cpp"}) do
        for _, name in ipairs(app_sources(cfg, ext)) do
            table.insert(out, name)
        end
    end
    return out
end

local function sdk_sources(cfg)
    local srcs = {}
    local function add(list)
        for _, s in ipairs(list) do table.insert(srcs, s) end
    end
    add(glob(path.join(C, "arch", ARCH, "*.c")))
    add(glob(path.join(C, "arch", ARCH, "*.S")))
    add(glob(path.join(C, "soc", SOC, "*.c")))
    add(glob(path.join(C, "drivers/*/*.c")))
    add(glob(path.join(C, "drivers/*/*.S")))
    add(glob(path.join(C, "lib/*.c")))
    add(glob(path.join(C, "lib/*.S")))
    add(glob(path.join(C, "lib/musl/*.c")))
    for _, component in ipairs(cfg.components) do
        add(glob(path.join(C, component, "*.c")))
        local kept = {}
        for _, s in ipairs(glob(path.join(C, component, "*/*.c"))) do
            if not (s:find("/test_apps/", 1, true) or s:find("/include/", 1, true)) then
                table.insert(kept, s)
            end
        end
        add(kept)
    end
    if #app_sources(cfg, "cpp") > 0 or cfg.cpp then
        table.insert(srcs, "components/lib/cxx/cxx.cpp")
    end
    if cfg.unit_main then
        table.insert(srcs, "xmake/unit_main.c")
    end
    return srcs
end

-- ---------------------------------------------------------------------------
-- flags: one list, in make's order

local BASE_FLAGS = {
    "-mabi=call0", "-mlongcalls", "-mtext-section-literals", "-O2", "-g",
    "-std=gnu23",
    "-ffreestanding", "-fno-builtin", "-ffunction-sections", "-fdata-sections",
    "-fstack-protector-strong", "-Wformat", "-Wformat-security", "-Wall",
    "-Wextra", "-Wno-unused-function",
}

-- the C++ flags replace the C standard and drop -fno-builtin (C++ wants the
-- compiler's builtins); everything else of BASE_FLAGS stays as the C build
local CXX_FLAGS = {
    "-std=gnu++23", "-fno-exceptions", "-fno-rtti", "-fno-threadsafe-statics",
    "-fno-use-cxa-atexit",
    -- -ffreestanding makes libstdc++'s <math.h> wrapper include <cmath>, which
    -- GCC 15 marks hosted-only; the ETL (etl/limits.h) needs the C <math.h>.
    -- The ETL uses ETL_NO_STL, so this is the only C wrapper it can reach.
    "-D_GLIBCXX_INCLUDE_NEXT_C_HEADERS",
}

local function includes(cfg)
    local incs = {
        path.join(C, "include"),
        path.join(C, "arch", ARCH),
        path.join(C, "soc", SOC),
        path.join(ROOT, "bench"),
        path.join(C, "lib/musl"),
    }
    for _, inc in ipairs(cfg.extra_includes) do
        if path.is_absolute(inc) then
            table.insert(incs, inc)
        elseif cfg.external and os.isdir(path.join(cfg.dir, inc)) then
            -- an external project's own include directory
            table.insert(incs, path.join(cfg.dir, inc))
        else
            table.insert(incs, path.join(ROOT, inc))
        end
    end
    for _, component in ipairs(cfg.components) do
        table.insert(incs, path.join(C, component, "include"))
    end
    if cfg.cpp then
        -- the Embedded Template Library: C++ only, so a C application never
        -- sees this directory (nor the ETL's etl_profile.h)
        table.insert(incs, path.join(C, "lib/etl/include"))
    end
    return incs
end

local function cfg_flags(cfg)
    local flags = {}
    for _, def in ipairs(cfg.defs) do
        for _, w in ipairs(words(def)) do table.insert(flags, w) end
    end
    table.insert(flags, "-DNDF_BOOT_LOAD_ADDR=" .. cfg.load_at)
    table.insert(flags, "-DNDF_XIP=" .. cfg.xip_num)
    table.insert(flags, "-DNDF_XIP_ADDR=" .. ws(cfg.xip_addr))
    table.insert(flags, "-DNDF_XIP_SIZE=" .. ws(cfg.xip_size))
    table.insert(flags, "-DNDF_OTA_XIP_OFF=" .. ws(cfg.ota_xip_off))
    table.insert(flags, "-DNDF_PART_TABLE_ADDR=" .. ws(cfg.part_table_addr))
    table.insert(flags, "-DNDF_RF_BANKS=" .. ws(cfg.rf_banks))   -- rf_dump.h: banks the engine may select (apps.json)
    local configh = path.join(cfg.dir, "ndf_config.h")
    if os.isfile(configh) then
        table.insert(flags, "-include")
        table.insert(flags, configh)
    end
    return flags
end

-- xmake drops repeated identical flags (and keeps the last one), so a flag and
-- its value would be torn apart when -include is used twice; one string per
-- option keeps them together (xmake splits it again into two arguments)
local function merge_option_flags(list)
    local out = {}
    local i = 1
    while i <= #list do
        if list[i] == "-include" and i + 1 <= #list then
            table.insert(out, "-include " .. list[i + 1])
            i = i + 2
        else
            table.insert(out, list[i])
            i = i + 1
        end
    end
    return out
end

local function flags(cfg, cxx)
    local f = {}
    for _, flag in ipairs(BASE_FLAGS) do
        -- C++: no -fno-builtin, and CXX_FLAGS carries the C++ standard instead
        if not (cxx and (flag == "-fno-builtin" or flag == "-std=gnu23")) then
            table.insert(f, flag)
        end
    end
    if cfg.no_accel then table.insert(f, "-DNDF_NO_ACCEL") end
    for _, flag in ipairs(cfg_flags(cfg)) do table.insert(f, flag) end
    for _, inc in ipairs(includes(cfg)) do table.insert(f, "-I" .. inc) end
    -- __FILE__ (and the debug info) must not depend on where the tree lives.
    -- The application's own sources are compiled by their path inside the tree,
    -- so that path is mapped back to the bare name the make build produced.
    table.insert(f, "-ffile-prefix-map=" .. cfg.dir .. "/=")
    if cfg.label and cfg.label ~= "" and cfg.label ~= "." then
        table.insert(f, "-ffile-prefix-map=" .. cfg.label .. "/=")
    end
    -- an external project compiles the SDK sources by their path relative to
    -- the project; map that prefix back to the SDK-relative one, so the images
    -- (and any __FILE__ strings) are the same as the in-tree build
    for _, prefix in ipairs(cfg.file_prefix_maps or {}) do
        if prefix ~= "" and prefix ~= "." then
            table.insert(f, "-ffile-prefix-map=" .. prefix .. "/=")
        end
    end
    -- the SDK root map goes last: gcc applies the maps from the end of the
    -- command line, so the SDK sources (including headers that embed __FILE__,
    -- e.g. the ETL's) are mapped to their SDK-relative path even when the SDK
    -- lives inside the project directory (build/.packages/...)
    table.insert(f, "-ffile-prefix-map=" .. ROOT .. "/=")
    if cxx then
        for _, flag in ipairs(CXX_FLAGS) do table.insert(f, flag) end
    end
    return f
end

-- ---------------------------------------------------------------------------
-- the context of one application

local function tool_in(ctx, name)
    if ctx.bindir then return path.join(ctx.bindir, PREFIX .. name) end
    return tool(name)
end

-- @param objname the target name, i.e. the <objectdir>/<name> directory
-- @param app_prefix the application's directory inside the object directory
local function make_context(cfg, objname, app_prefix, app)
    local ctx = {
        app = app, cfg = cfg, dir = cfg.dir, out = cfg.out,
        bindir = cfg.bindir, esptool = cfg.esptool,
        external = cfg.external or false,
    }
    ctx.gcc = tool_in(ctx, "gcc")
    ctx.gxx = tool_in(ctx, "g++")
    ctx.size = tool_in(ctx, "size")
    ctx.objcopy = tool_in(ctx, "objcopy")
    ctx.readelf = tool_in(ctx, "readelf")
    ctx.nm = tool_in(ctx, "nm")
    ctx.addr2line = tool_in(ctx, "addr2line")
    ctx.cflags = flags(cfg, false)
    ctx.cxxflags = flags(cfg, true)
    ctx.link_ld_in = path.join(C, "soc", SOC, "link.ld.in")
    ctx.link_ld = path.join(ctx.out, "link.ld")
    ctx.elf = path.join(ctx.out, "app.elf")
    ctx.map = path.join(ctx.out, "app.map")
    ctx.app_bin = path.join(ctx.out, "app.bin")
    ctx.xip_bin = path.join(ctx.out, "xip.bin")
    ctx.ota_bin = path.join(ctx.out, "ota.bin")
    ctx.loader_bin = path.join(ctx.out, "loader.bin")
    ctx.loader_elf = path.join(ctx.out, "loader.elf")
    ctx.rtcboot_bin = path.join(ctx.out, "rtcboot.bin")
    ctx.rtcboot_elf = path.join(ctx.out, "rtcboot.elf")
    ctx.partitions_bin = path.join(ctx.out, "partitions.bin")
    ctx.stamp = path.join(ctx.out, "config.stamp")
    ctx.objdir = path.join(ctx.out, ".objs", objname)
    ctx.ndf_link_dir = path.join(ctx.out, "ndf")
    ctx.app_link_dir = path.join(ctx.out, "app")
    ctx.app_prefix = app_prefix
    ctx.sdk_sources = sdk_sources(cfg)
    ctx.app_sources = app_source_list(cfg)

    -- the objects, in make's link order, by the path the linker must see
    -- (an external build recomputes them from the xmake object files)
    ctx.objects = {}
    for _, rel in ipairs(ctx.sdk_sources) do
        table.insert(ctx.objects, path.join(ctx.ndf_link_dir, rel .. ".o"))
    end
    for _, name in ipairs(ctx.app_sources) do
        table.insert(ctx.objects, path.join(ctx.app_link_dir, name .. ".o"))
    end
    return ctx
end

local function context(app)
    local cfg = cfg_of(app)
    return make_context(cfg, app.target, app.path, app)
end

-- ---------------------------------------------------------------------------
-- configure: called from the target's on_load

-- one target per registry entry; refuse to run with a stale application list
local function check_list(app_paths)
    if checked then return end
    checked = true
    local reg = registry()
    local have = {}
    for _, p in ipairs(app_paths) do have[p] = true end
    local missing = {}
    for _, app in ipairs(reg.list) do
        if not have[app.path] then table.insert(missing, app.path) end
    end
    if #missing > 0 then
        raise("xmake/apps.lua is out of date: apps.json also lists %s (run `xmake sync-apps`)",
              table.concat(missing, ", "))
    end
    for _, p in ipairs(app_paths) do
        if not reg.by_path[p] then
            raise("xmake/apps.lua lists %s, which is not in apps.json (run `xmake sync-apps`)", p)
        end
    end
end

-- add the SDK sources of a build; `base` is the directory the files are named
-- relative to (nil: the paths are already relative to the SDK root, in-tree)
local function add_sdk_files(target, ctx, base)
    local function fullname(rel)
        return base and path.join(base, rel) or rel
    end
    local function map(list)
        local out = {}
        for _, item in ipairs(list) do table.insert(out, fullname(item)) end
        return out
    end
    -- the key xmake uses for a file: absolute files are stored relative to the
    -- project directory, and the file configs must use the same key
    local function configkey(rel)
        local file = fullname(rel)
        if path.is_absolute(file) then
            return path.relative(file, PROJECTDIR)
        end
        return file
    end
    local plain, nosp, musl, asm, cxx = {}, {}, {}, {}, {}
    for _, rel in ipairs(ctx.sdk_sources) do
        if rel == "components/lib/math.c" or rel == "components/lib/mathf.c" then
            table.insert(nosp, rel)
        elseif rel:find("^components/lib/musl/") then
            table.insert(musl, rel)
        elseif rel:endswith(".S") then
            table.insert(asm, rel)
        elseif rel:endswith(".cpp") then
            table.insert(cxx, rel)
        else
            table.insert(plain, rel)
        end
    end
    target:add("files", map(plain))
    target:add("files", map(cxx))
    target:add("files", map(asm))
    -- imported musl math: its own header, no warnings
    target:add("files", map(musl))
    for _, rel in ipairs(musl) do
        target:fileconfig_add(configkey(rel), {cxflags = {"-include " .. path.join(C, "lib/musl/features.h"), "-w"}})
    end
    -- libm entry points are pure arithmetic on scalars: a canary only costs cycles
    target:add("files", map(nosp))
    for _, rel in ipairs(nosp) do
        target:fileconfig_add(configkey(rel), {cxflags = "-fno-stack-protector"})
    end
end

local function add_app_files(target, ctx)
    local ac, as_, acxx = {}, {}, {}
    for _, name in ipairs(ctx.app_sources) do
        local full = path.join(ctx.dir, name)
        if name:endswith(".S") then
            table.insert(as_, full)
        elseif name:endswith(".cpp") then
            table.insert(acxx, full)
        else
            table.insert(ac, full)
        end
    end
    target:add("files", ac)
    target:add("files", acxx)
    target:add("files", as_)
end

function configure(target, app_path, app_paths)
    if app_paths then check_list(app_paths) end
    local app = registry().by_path[app_path]
    if not app then
        raise("%s is not an application in apps.json", app_path)
    end
    local ctx = context(app)
    target:set("targetdir", ctx.out)
    target:set("objectdir", path.join(ctx.out, ".objs"))
    target:set("cflags", merge_option_flags(ctx.cflags))
    target:set("cxxflags", merge_option_flags(ctx.cxxflags))
    -- .S goes through the same compiler and the same flags (it is preprocessed)
    target:set("asflags", merge_option_flags(ctx.cflags))

    add_sdk_files(target, ctx, nil)
    add_app_files(target, ctx)

    contexts[target:name()] = ctx
end

local function ctx_of(target)
    local ctx = contexts[target:name()]
    if not ctx then raise("esp-ndf: %s was not configured", target:name()) end
    return ctx
end

-- ---------------------------------------------------------------------------
-- the two halves of the object directory, as the linker script expects them

-- the SDK objects of an external build: the xmake object files of the current
-- target, in the SDK source order, seen through <out>/ndf -> <objectdir>
local function external_sdk_objects(target, ctx)
    local objectdir = target:objectdir()
    local objects = {}
    for _, rel in ipairs(ctx.sdk_sources) do
        -- the source path as xmake stored it (relative to the project directory)
        local stored = path.relative(path.join(ROOT, rel), PROJECTDIR)
        local object = target:objectfile(stored)
        local relobj = path.relative(object, objectdir)
        table.insert(objects, {rel = rel, object = object,
                               link = path.join(ctx.ndf_link_dir, relobj)})
    end
    return objects
end

-- the application sources of an external build, sorted like the in-tree ones
local function external_app_sources(target, ctx)
    local sdkstored = {}
    for _, rel in ipairs(ctx.sdk_sources) do
        sdkstored[path.relative(path.join(ROOT, rel), PROJECTDIR)] = true
    end
    local rank = {[".c"] = 1, [".S"] = 2, [".cpp"] = 3, [".cc"] = 3, [".cxx"] = 3}
    local list = {}
    for _, src in ipairs(target:sourcefiles()) do
        if not sdkstored[src] then
            table.insert(list, src)
        end
    end
    table.sort(list, function (a, b)
        local ra = rank[path.extension(b)] or 9
        local rb = rank[path.extension(a)] or 9
        if ra ~= rb then return ra < rb end
        return a < b
    end)
    return list
end

-- link the external application objects through <out>/app/<source>.o, so the
-- linker script sees the same `*build?app?*.o` paths as in-tree
local function prepare_external_objects(target, ctx)
    os.mkdir(path.join(ctx.out, ".objs"))
    os.mkdir(ctx.objdir)
    force_link(ctx.objdir, ctx.ndf_link_dir)
    os.mkdir(ctx.app_link_dir)
    local objects = {}
    for _, info in ipairs(external_sdk_objects(target, ctx)) do
        table.insert(objects, info.link)
    end
    ctx.app_abs = {}
    for _, src in ipairs(external_app_sources(target, ctx)) do
        local object = target:objectfile(src)
        local link = path.join(ctx.app_link_dir, src .. ".o")
        os.mkdir(path.directory(link))
        if not (os.isfile(link) or os.isdir(link)) then
            os.ln(object, link)
        end
        table.insert(objects, link)
        table.insert(ctx.app_abs, path.join(PROJECTDIR, src))
    end
    ctx.objects = objects
end

local function prepare_links(ctx)
    os.mkdir(path.join(ctx.out, ".objs"))
    os.mkdir(ctx.objdir)
    force_link(ctx.objdir, ctx.ndf_link_dir)
    if ctx.app_prefix and ctx.app_prefix ~= "" then
        force_link(path.join(ctx.objdir, ctx.app_prefix), ctx.app_link_dir)
    end
end

-- ---------------------------------------------------------------------------
-- rebuild everything when the effective configuration changes (config.stamp)

local function stamp_text(ctx)
    local cfg = ctx.cfg
    return table.concat({
        table.concat(ctx.cflags, " "),
        ws(cfg.stack0), ws(cfg.stack1), ws(cfg.flash_mode), ws(cfg.flash_freq),
        ws(cfg.xip), ws(cfg.xip_addr), ws(cfg.xip_size), ws(cfg.boot_fast),
        ws(cfg.boot_load_addr), ws(cfg.rf_banks), ctx.bindir or toolchain_root(),
    }, " ")
end

local function update_stamp(ctx)
    local old = readfile(ctx.stamp)
    local new = stamp_text(ctx)
    if old == new then return false end
    -- make rebuilt every object, the linker script and the images when
    -- config.stamp changed: do the same
    os.tryrm(path.join(ctx.out, ".objs"))
    for _, f in ipairs({ctx.elf, ctx.app_bin, ctx.xip_bin, ctx.ota_bin,
                        ctx.loader_bin, ctx.loader_elf, ctx.rtcboot_bin,
                        ctx.rtcboot_elf, ctx.map, ctx.link_ld}) do
        os.tryrm(f)
    end
    os.mkdir(ctx.out)
    writefile(ctx.stamp, new)
    return true
end

-- a failed compile must not leave the previous image looking current
local function drop_stale_images(ctx)
    if not os.isfile(ctx.elf) then return end
    local em = mtime(ctx.elf)
    local function stale()
        for _, f in ipairs({ctx.app_bin, ctx.xip_bin, ctx.ota_bin}) do
            os.tryrm(f)
        end
    end
    for _, rel in ipairs(ctx.sdk_sources) do
        if mtime(path.join(ROOT, rel)) > em then return stale() end
    end
    for _, file in ipairs(ctx.app_abs or {}) do
        if mtime(file) > em then return stale() end
    end
    if not ctx.app_abs then
        for _, name in ipairs(ctx.app_sources) do
            if mtime(path.join(ctx.dir, name)) > em then return stale() end
        end
    end
end

function prepare(target)
    local ctx = ctx_of(target)
    update_stamp(ctx)
    if ctx.external then
        prepare_external_objects(target, ctx)
    else
        prepare_links(ctx)
    end
    drop_stale_images(ctx)
end

-- ---------------------------------------------------------------------------
-- link.ld: components/soc/esp32s3/link.ld.in through the C preprocessor

local function write_link_ld(ctx)
    local cfg = ctx.cfg
    local argv = {"-E", "-P", "-x", "c"}
    for _, def in ipairs(cfg.defs) do
        for _, w in ipairs(words(def)) do table.insert(argv, w) end
    end
    local configh = path.join(cfg.dir, "ndf_config.h")
    if os.isfile(configh) then
        table.insert(argv, "-include")
        table.insert(argv, configh)
    end
    table.insert(argv, "-DNDF_BOOT_FAST=" .. cfg.boot_fast_num)
    table.insert(argv, "-DNDF_XIP=" .. cfg.xip_num)
    table.insert(argv, "-DNDF_XIP_ADDR=" .. ws(cfg.xip_addr))
    table.insert(argv, "-DNDF_XIP_SIZE=" .. ws(cfg.xip_size))
    table.insert(argv, "-DNDF_RF_LOW=" .. rf_low(cfg))   -- lowest SRAM bank this app reserves (link.ld.in: _rf_low)
    local tmp = ctx.link_ld .. ".tmp"
    table.insert(argv, ctx.link_ld_in)
    table.insert(argv, "-o")
    table.insert(argv, tmp)
    os.mkdir(ctx.out)
    os.execv(ctx.gcc, argv)
    local new = readfile(tmp)
    os.tryrm(tmp)
    write_if_changed(ctx.link_ld, new)
end

-- ---------------------------------------------------------------------------
-- link: the exact gcc command line of make/project.mk

function link(target)
    local ctx = ctx_of(target)
    local cfg = ctx.cfg
    write_link_ld(ctx)
    local inputs = {ctx.link_ld, ctx.stamp}
    table.join2(inputs, ctx.objects)
    if not out_of_date(ctx.elf, inputs) then return end
    local argv = {}
    for _, flag in ipairs(ctx.cflags) do table.insert(argv, flag) end
    table.insert(argv, "-nostdlib")
    table.insert(argv, "-T")
    table.insert(argv, ctx.link_ld)
    table.insert(argv, "-Wl,--gc-sections")
    table.insert(argv, "-Wl,--defsym=NDF_STACK0_SIZE=" .. ws(cfg.stack0))
    table.insert(argv, "-Wl,--defsym=NDF_STACK1_SIZE=" .. ws(cfg.stack1))
    table.insert(argv, "-Wl,-Map=" .. ctx.map)
    table.insert(argv, "-o")
    table.insert(argv, ctx.elf)
    table.join2(argv, ctx.objects)
    os.mkdir(ctx.out)
    local ok, errs = os.execv(ctx.gcc, argv, {try = true})
    if ok ~= 0 then
        raise("linking %s failed: %s", ctx.elf, tostring(errs or ""))
    end
    os.execv(ctx.size, {ctx.elf})
end

-- ---------------------------------------------------------------------------
-- the images

local function varargs_append(dst, src)
    for _, v in ipairs(src) do table.insert(dst, v) end
    return dst
end

local function inc_flags(ctx)
    local f = {}
    for _, inc in ipairs(includes(ctx.cfg)) do
        table.insert(f, "-I" .. inc)
    end
    return f
end

local function build_app_bin(ctx)
    local cfg = ctx.cfg
    local esp = ctx.esptool or esptool()
    local flash_args = {"--chip", SOC, "elf2image",
                        "--flash_mode", ws(cfg.flash_mode),
                        "--flash_freq", ws(cfg.flash_freq)}
    local app_ram = path.join(ctx.out, "app_ram.elf")
    try
    {
        function ()
            local _, errs = os.iorunv(ctx.objcopy,
                {"-R", ".flash.text", "-R", ".flash.rodata", ctx.elf, app_ram})
            for _, line in ipairs((errs or ""):split("\n", {plain = true})) do
                if line ~= "" and not line:find("empty loadable segment", 1, true) then
                    print(line)
                end
            end
        end,
        catch
        {
            function (errors)
            end
        }
    }
    local argv = varargs_append({}, flash_args)
    table.insert(argv, "-o")
    table.insert(argv, ctx.app_bin)
    table.insert(argv, app_ram)
    os.iorunv(esp, argv)

    -- xip.bin: .flash.text, then .flash.rodata
    local text_bin = path.join(ctx.out, "xip_text.bin")
    local ro_bin = path.join(ctx.out, "xip_ro.bin")
    os.execv(ctx.objcopy, {"-O", "binary", "-j", ".flash.text", ctx.elf, text_bin})
    os.execv(ctx.objcopy, {"-O", "binary", "-j", ".flash.rodata", ctx.elf, ro_bin})
    write_if_changed(ctx.xip_bin, (readfile(text_bin) or "") .. (readfile(ro_bin) or ""))
    if os.filesize(ctx.xip_bin) > num(cfg.xip_size) then
        os.tryrm(ctx.app_bin)
        raise("xip.bin larger than XIP_SIZE (%s)", ws(cfg.xip_size))
    end

    -- exact panic backtraces: the unwind table goes into app.bin
    os.iorunv("python3", {path.join(ROOT, "tools/mkunwind.py"),
                         ctx.readelf, ctx.nm, ctx.elf, ctx.app_bin})

    if os.filesize(ctx.app_bin) + num(cfg.load_at) > num(cfg.part_table_addr) then
        os.tryrm(ctx.app_bin)
        raise("image larger than PART_TABLE_ADDR (%s): would overwrite the partition table",
              ws(cfg.part_table_addr))
    end

    -- ota.bin: app.bin padded to OTA_XIP_OFF, xip.bin after it
    local bytes = readfile(ctx.app_bin) or ""
    local xip = readfile(ctx.xip_bin) or ""
    local off = num(cfg.ota_xip_off)
    if #bytes > off then
        raise("app.bin larger than OTA_XIP_OFF (%s)", ws(cfg.ota_xip_off))
    end
    if #xip > 0 then
        write_if_changed(ctx.ota_bin, bytes .. string.rep("\255", off - #bytes) .. xip)
    else
        write_if_changed(ctx.ota_bin, bytes)
    end
    print("built " .. ctx.app_bin)
end

local function build_loader(ctx, elf, mapfile, final_bin, extra_defs, what)
    local cfg = ctx.cfg
    local esp = ctx.esptool or esptool()
    local srcs = {
        path.join(C, "soc", SOC, "loader/loader.S"),
        path.join(C, "soc", SOC, "loader/loader.c"),
        path.join(C, "soc", SOC, "regi2c.c"),
    }
    local inputs = {path.join(C, "soc", SOC, "loader", mapfile), ctx.stamp}
    table.join2(inputs, srcs)
    if not out_of_date(final_bin, inputs) then return end

    local argv = {"-mabi=call0", "-mtext-section-literals", "-Os",
                  "-ffreestanding", "-nostdlib", "-ffunction-sections",
                  "-fdata-sections"}
    table.join2(argv, inc_flags(ctx))
    table.join2(argv, cfg_flags(cfg))
    if extra_defs then table.join2(argv, extra_defs) end
    if cfg.boot_trace then table.insert(argv, "-DNDF_BOOT_TRACE=1") end
    table.insert(argv, "-Wl,--gc-sections")
    table.insert(argv, "-T")
    table.insert(argv, path.join(C, "soc", SOC, "loader", mapfile))
    table.insert(argv, "-o")
    table.insert(argv, elf)
    table.join2(argv, srcs)
    local ok, errs = os.execv(ctx.gcc, argv, {try = true})
    if ok ~= 0 then
        raise("linking %s failed: %s", elf, tostring(errs or ""))
    end

    if what == "rtcboot" then
        -- .data must be empty: the stage is copied raw
        local out = os.iorunv(ctx.size, {"-A", elf})
        local datasize = 0
        for line in (out or ""):gmatch("[^\n]+") do
            local name, size = line:match("^(%S+)%s+(%d+)")
            if name == ".data" then datasize = tonumber(size) or 0 end
        end
        if datasize ~= 0 then
            raise("rtcboot: .data must be empty (copied raw)")
        end
        local jmp = path.join(ctx.out, "rtcboot_jmp.raw")
        local raw = path.join(ctx.out, "rtcboot.raw")
        os.execv(ctx.objcopy, {"-O", "binary", "-j", ".rtc", elf, jmp})
        os.execv(ctx.objcopy, {"-O", "binary", "-j", ".text", elf, raw})
        local j = readfile(jmp) or ""
        local d = readfile(raw) or ""
        j = j .. string.rep("\0", (4 - #j % 4) % 4)
        d = d .. string.rep("\0", (4 - #d % 4) % 4)
        write_if_changed(final_bin, string.pack("<I4I4I4", 0x42435452, #j, #d) .. j .. d)
        print(string.format("built %s (%d bytes, RTC boot stage)", final_bin, os.filesize(final_bin)))
    else
        local esp_argv = {"--chip", SOC, "elf2image",
                          "--flash_mode", ws(cfg.flash_mode),
                          "--flash_freq", ws(cfg.flash_freq),
                          "-o", final_bin, elf}
        os.iorunv(esp, esp_argv)
        print(string.format("built %s (%d bytes; the ROM loads only this)",
            final_bin, os.filesize(final_bin)))
    end
end

-- the partition table of an external project (the in-tree build generates it
-- with `xmake partition`, the addon has no namespaced task)
local function build_partitions(ctx)
    local parts = ctx.cfg.parts or path.join(ROOT, "tools/partitions.csv")
    local inputs = {parts, path.join(ROOT, "tools/mkpart.py")}
    if out_of_date(ctx.partitions_bin, inputs) then
        os.mkdir(ctx.out)
        os.vrunv("python3", {path.join(ROOT, "tools/mkpart.py"), parts, ctx.partitions_bin})
        print("built " .. ctx.partitions_bin)
    end
end

function images(target)
    local ctx = ctx_of(target)
    os.mkdir(ctx.out)
    if out_of_date(ctx.app_bin, {ctx.elf}) then
        build_app_bin(ctx)
    end
    if ctx.cfg.load_at ~= "0" then
        build_loader(ctx, ctx.loader_elf, "loader.ld", ctx.loader_bin, nil, "loader")
        build_loader(ctx, ctx.rtcboot_elf, "loader_rtc.ld", ctx.rtcboot_bin,
                     {"-DNDF_LOADER_RTC=1"}, "rtcboot")
    end
    if ctx.external then
        build_partitions(ctx)
    end
end

-- ---------------------------------------------------------------------------
-- external driver (the esp-ndf addon)
--
-- The addon rule resolves its project (rule parameters, app.cfg, xmake f
-- options) and hands the result to engine_configure() as a plain table.  The
-- in-tree configure() above keeps using apps.json; both share the same source
-- lists, flags, linker script and image code, so the images stay identical.

local function list_of(v)
    if v == nil then return {} end
    if type(v) == "table" then
        local out = {}
        for _, item in ipairs(v) do table.insert(out, tostring(item)) end
        return out
    end
    return words(tostring(v))
end

-- configure a target of an external project
--
-- @param opt the resolved configuration, e.g.
--            {dir = <project>, sdk_dir = <sdk>, bindir = <xtensa>/bin,
--             esptool = <esptool>, components = {"ble_host"}, xip = "all",
--             stack0 = 4096, stack1 = 4096, defs = {"-DFOO"},
--             extra_includes = {"components/drivers/rf"}, rf_banks = 6,
--             parts = <partitions.csv>, unit_main = false, cpp = false,
--             flash_mode = "dio", xip_addr = "0x300000", ...}
function engine_configure(target, opt)
    opt = opt or {}
    local sdk = opt.sdk_dir
    if not sdk or tostring(sdk) == "" then
        raise("esp-ndf: the SDK directory is not set, please set $NDF_SDK_DIR to the esp-ndf-sdk tree")
    end
    set_sdkdir(sdk)

    local cfg = new_cfg(path.absolute(opt.dir or PROJECTDIR))
    cfg.label = nil
    cfg.external = true
    cfg.sdk_dir = ROOT
    cfg.bindir = opt.bindir
    cfg.esptool = opt.esptool
    cfg.file_prefix_maps = {}
    -- the compiler names the SDK sources by their path relative to this
    -- project; map that prefix back to the SDK-relative one, so __FILE__ and
    -- the debug info do not depend on where the project lives
    local sdkrel = path.relative(ROOT, PROJECTDIR)
    if sdkrel and sdkrel ~= "." and sdkrel ~= "" then
        table.insert(cfg.file_prefix_maps, sdkrel)
    end

    local from_param = {}
    for _, key in ipairs(JSON_KEYS) do
        if opt[key] ~= nil then
            cfg[key] = tostring(opt[key])
            from_param[key] = true
        end
    end
    for _, d in ipairs(list_of(opt.defs)) do table.insert(cfg.defs, d) end
    for _, c in ipairs(list_of(opt.components)) do table.insert(cfg.components, c) end
    for _, inc in ipairs(list_of(opt.extra_includes)) do table.insert(cfg.extra_includes, inc) end
    if opt.unit_main then cfg.unit_main = true end
    if opt.cpp ~= nil then cfg.cpp = truthy(opt.cpp) end
    if opt.boot_trace ~= nil then cfg.boot_trace = truthy(opt.boot_trace) end
    if opt.parts ~= nil then cfg.parts = tostring(opt.parts) end

    -- cpp = true forces the C++ path, cpp = false turns it off; only when the
    -- parameter is absent do the application's own sources decide
    if opt.cpp == nil then
        for _, src in ipairs(target:sourcefiles()) do
            local ext = path.extension(src)
            if ext == ".cpp" or ext == ".cc" or ext == ".cxx" then
                cfg.cpp = true
                break
            end
        end
    end

    apply_cfg_lines(cfg, cfg_lines(cfg.dir), from_param)
    apply_build_options(cfg)
    finalize_cfg(cfg)

    local ctx = make_context(cfg, target:name(), "")
    -- the in-tree project sets these at the project scope; an addon include is
    -- too late for them, so the rule sets them on the target itself
    target:set("policy", "build.ccache", false)
    target:set("policy", "check.auto_ignore_flags", false)
    target:set("policy", "check.auto_map_flags", false)
    target:set("policy", "build.intermediate_directory", false)
    target:set("kind", "binary")
    target:set("extension", ".elf")
    target:set("filename", "app.elf")
    target:set("targetdir", ctx.out)
    target:set("objectdir", path.join(ctx.out, ".objs"))
    target:set("cflags", merge_option_flags(ctx.cflags))
    target:set("cxxflags", merge_option_flags(ctx.cxxflags))
    -- .S goes through the same compiler and the same flags (it is preprocessed)
    target:set("asflags", merge_option_flags(ctx.cflags))
    add_sdk_files(target, ctx, ROOT)
    contexts[target:name()] = ctx
end

function engine_prepare(target) return prepare(target) end
function engine_link(target) return link(target) end
function engine_images(target) return images(target) end

-- the esptool write_flash command of an external target (the addon prints it
-- for a dry run, or runs it on `xmake install`)
function engine_flash_argv(target, opts)
    opts = opts or {}
    local ctx = ctx_of(target)
    local cfg = ctx.cfg
    local portname = opts.port or opt("port") or port()
    local argv = {"--chip", SOC}
    if portname and tostring(portname) ~= "" then
        table.join2(argv, {"-p", tostring(portname)})
    end
    if opts.baud and tostring(opts.baud) ~= "" then
        table.join2(argv, {"--baud", tostring(opts.baud)})
    end
    table.insert(argv, "write_flash")
    if cfg.load_at ~= "0" then
        table.join2(argv, {"0x0", ctx.loader_bin, "0x1000", ctx.rtcboot_bin,
                           cfg.load_at, ctx.app_bin})
    else
        table.join2(argv, {"0x0", ctx.app_bin})
    end
    if cfg.xip_num ~= "0" then
        table.join2(argv, {ws(cfg.xip_addr), ctx.xip_bin})
    end
    if os.isfile(ctx.partitions_bin) then
        table.join2(argv, {ws(cfg.part_table_addr), ctx.partitions_bin})
    end
    return ctx.esptool or esptool(), argv
end

-- ---------------------------------------------------------------------------
-- the application of the current directory, or --app=<path>

function selected_app()
    local cwd = ws(os.workingdir())
    if cwd ~= "" then
        local rel = ws(path.relative(cwd, ROOT):gsub("/+$", ""))
        if registry().by_path[rel] then return registry().by_path[rel] end
    end
    local given = opt("app")
    if given then
        given = ws(given:gsub("/+$", ""))
        return registry().by_path[given]
    end
    return nil
end

function selected_or_error()
    local app = selected_app()
    if not app then
        raise("no application selected: run xmake in an application folder, or `xmake f --app=<path>`")
    end
    return app
end

local function run(program, argv, dry, curdir)
    if dry then
        print(program .. " " .. table.concat(argv, " "))
        return
    end
    local o = {}
    if curdir then o.curdir = curdir end
    os.execv(program, argv, o)
end

-- ---------------------------------------------------------------------------
-- tasks

function task_sync_apps()
    local reg = registry()
    local lines = {
        "-- Generated from apps.json by `xmake sync-apps` (which reads apps.json): the path of every",
        "-- application, in registry order.  apps.json stays the one place the settings live;",
        "-- this list only lets the project script define one xmake target per application",
        "-- (xmake 3 does not let xmake.lua read files while it is being loaded).",
        "NDF_APPS =",
        "{",
    }
    local width = 0
    for _, app in ipairs(reg.list) do width = math.max(width, #app.path) end
    width = width + 4
    for _, app in ipairs(reg.list) do
        table.insert(lines, string.format('    %-' .. width .. 's', '"' .. app.path .. '",'))
    end
    table.insert(lines, "}")
    local file = path.join(HERE, "apps.lua")
    if write_if_changed(file, table.concat(lines, "\n") .. "\n") then
        print("updated " .. file)
    else
        print(file .. " is up to date")
    end
end

function task_flash(dry)
    local app = selected_or_error()
    local ctx = context(app)
    -- flash: all
    os.execv(os.programfile(), {"b", app.target})
    local argv = {"--chip", SOC, "-p", port(), "write_flash"}
    if ctx.cfg.load_at ~= "0" then
        table.join2(argv, {"0x0", ctx.loader_bin, "0x1000", ctx.rtcboot_bin,
                           ctx.cfg.load_at, ctx.app_bin})
    else
        table.join2(argv, {"0x0", ctx.app_bin})
    end
    if ctx.cfg.xip_num ~= "0" then
        table.join2(argv, {ws(ctx.cfg.xip_addr), ctx.xip_bin})
    end
    run(esptool(), argv, dry)
end

function task_monitor(dry)
    selected_or_error()
    run("python3", {"-m", "serial.tools.miniterm", port(), "115200"}, dry)
end

function task_partition(dry)
    local app = selected_or_error()
    local ctx = context(app)
    local parts = ctx.cfg.parts or path.join(ROOT, "tools/partitions.csv")
    local out = path.join(ctx.out, "partitions.bin")
    os.mkdir(ctx.out)
    run("python3", {path.join(ROOT, "tools/mkpart.py"), parts, out}, dry)
    run(esptool(), {"--chip", SOC, "-p", port(), "write_flash",
                    ws(ctx.cfg.part_table_addr), out}, dry)
end

function task_backtrace(addrs)
    local app = selected_or_error()
    local ctx = context(app)
    addrs = addrs or os.getenv("ADDR")
    if not addrs or ws(addrs) == "" then
        raise("no addresses: xmake backtrace --addr=\"0x4037.. 0x4037..\"")
    end
    local argv = {"-pfiaC", "-e", ctx.elf}
    table.join2(argv, words(addrs))
    os.execv(ctx.addr2line, argv)
end

function task_menuconfig()
    local app = selected_or_error()
    local dir = path.join(ROOT, app.path)
    run("python3", {path.join(ROOT, "tools/ndfconfig/ndfconfig.py"), dir}, false, dir)
end

function task_config_doc()
    run("python3", {path.join(ROOT, "tools/ndfconfig/ndfconfig.py"), "--doc",
                    path.join(ROOT, "docs/CONFIG.md")}, false, ROOT)
end

function task_test()
    local app = selected_or_error()
    local dir = path.join(ROOT, app.path)
    run("python3", {path.join(ROOT, "tools/ndf_test.py"), "run", dir}, false, dir)
end

-- the system include dirs of the real compiler: `<compiler> -E -v -x <lang> /dev/null`
-- prints them on stderr between the two sentinel lines; keep absolute paths only
local clangd_sysdirs = {}
local function clangd_system_includes(program, lang)
    local dirs = clangd_sysdirs[lang]
    if not dirs then
        local out, err = os.iorunv(program, {"-E", "-v", "-x", lang, "/dev/null"})
        dirs = {}
        local in_list = false
        for line in tostring(err or ""):gmatch("[^\r\n]+") do
            if line == "#include <...> search starts here:" then
                in_list = true
            elseif line == "End of search list." then
                break
            elseif in_list then
                line = ws(line)
                if line ~= "" and path.is_absolute(line) then
                    table.insert(dirs, line)
                end
            end
        end
        if #dirs == 0 then
            raise("no system include dirs from %s", program)
        end
        clangd_sysdirs[lang] = dirs
    end
    return dirs
end

-- pick compiler, -x mode and semantic flags from the file extension,
-- not from the application language
local function clangd_file_mode(ctx, absfile)
    if absfile:endswith(".cpp") or absfile:endswith(".cc") or absfile:endswith(".cxx") then
        return "c++", ctx.gxx, "c++"
    elseif absfile:endswith(".S") then
        return "asm", ctx.gcc, "assembler-with-cpp"
    else
        return "c", ctx.gcc, "c"
    end
end

local function clangd_shquote(a)
    if a:find(" ", 1, true) or a:find("\t", 1, true) then
        return "'" .. a .. "'"
    end
    return a
end

-- one compile_commands.json entry for one source file (shared by the in-tree
-- task and the external-project engine entry point)
local function clangd_entry(ctx, absfile, musl)
    local kind, program, xmode = clangd_file_mode(ctx, absfile)
    -- c and asm share gcc's C system dirs; only c++ uses g++'s
    local dirs_key = (kind == "c++") and "c++" or "c"
    -- semantic flags only: no -mabi=call0 -mlongcalls ... (clang rejects them)
    local flags = {program, "-target=xtensa-" .. SOC .. "-elf", "-nostdinc"}
    for _, dir in ipairs(clangd_system_includes(program, dirs_key)) do
        table.insert(flags, "-isystem" .. dir)
    end
    if kind == "c++" then
        -- -nostdinc drops clang's own C++ headers; gcc's -v list carries them
        for _, flag in ipairs(CXX_FLAGS) do table.insert(flags, flag) end
        table.insert(flags, "-fshort-wchar")
        table.insert(flags, "-D__WCHAR_MIN__=0")
    elseif kind == "c" then
        table.insert(flags, "-std=gnu23")
        table.insert(flags, "-ffreestanding")
        table.insert(flags, "-fno-builtin")
    end
    -- kind == "asm": no -std / -ffreestanding / -fno-builtin / -fshort-wchar
    if musl then
        table.insert(flags, "-include")
        table.insert(flags, path.join(C, "lib/musl/features.h"))
    end
    for _, flag in ipairs(cfg_flags(ctx.cfg)) do table.insert(flags, flag) end
    for _, inc in ipairs(includes(ctx.cfg)) do table.insert(flags, "-I" .. inc) end
    table.insert(flags, "-x")
    table.insert(flags, xmode)
    table.insert(flags, "-c")
    table.insert(flags, absfile)
    local quoted = {}
    for _, f in ipairs(flags) do table.insert(quoted, clangd_shquote(f)) end
    return {directory = PROJECTDIR, command = table.concat(quoted, " "), file = absfile}
end

-- write compile_commands.json (json.encode + write_if_changed + the one-line print)
local function write_compile_commands(ctx, entries, outfile, label)
    write_if_changed(outfile, json.encode(entries) .. "\n")
    print("compile_commands.json: " .. #entries .. " entries for " .. label
        .. " (" .. outfile .. ", generated and gitignored)")
end

function task_clangd(app)
    if app then
        app = ws(app:gsub("/+$", ""))
        local found = registry().by_path[app]
        if not found then
            raise("%s is not an application in apps.json (run `xmake sync-apps`)", app)
        end
        app = found
    else
        app = selected_or_error()
    end
    local ctx = context(app)
    local entries = {}
    for _, rel in ipairs(ctx.sdk_sources) do
        table.insert(entries, clangd_entry(ctx, path.join(ROOT, rel),
            rel:find("^components/lib/musl/") ~= nil))
    end
    for _, name in ipairs(ctx.app_sources) do
        table.insert(entries, clangd_entry(ctx, path.join(ctx.dir, name), false))
    end
    write_compile_commands(ctx, entries, path.join(ROOT, "compile_commands.json"), app.path)
end

-- compile_commands.json for an external (addon) project: SDK sources plus the
-- application's own sources, written next to the project
function engine_clangd(target)
    local ctx = ctx_of(target)
    local entries = {}
    for _, rel in ipairs(ctx.sdk_sources) do
        table.insert(entries, clangd_entry(ctx, path.join(ROOT, rel),
            rel:find("^components/lib/musl/") ~= nil))
    end
    for _, src in ipairs(external_app_sources(target, ctx)) do
        table.insert(entries, clangd_entry(ctx, path.join(PROJECTDIR, src), false))
    end
    write_compile_commands(ctx, entries, path.join(PROJECTDIR, "compile_commands.json"), target:name())
end

function task_list(filter)
    local argv = {path.join(ROOT, "tools/ndf_test.py"), "list"}
    if filter and ws(filter) ~= "" then
        table.insert(argv, "T=" .. filter)
    end
    run("python3", argv, false, ROOT)
end

function task_build_all(paths)
    local argv = {path.join(ROOT, "tools/build_all.py")}
    if paths then table.join2(argv, paths) end
    run("python3", argv, false, ROOT)
end

function task_security_test(rounds)
    local argv = {path.join(ROOT, "tools/security_test.sh")}
    if rounds and ws(rounds) ~= "" then table.insert(argv, ws(rounds)) end
    run("bash", argv, false, ROOT)
end

function task_clean()
    local app = selected_or_error()
    for _, sub in ipairs({"build", "build-noaccel"}) do
        local out = path.join(ROOT, app.path, sub)
        if os.isdir(out) then
            os.tryrm(out)
            print("removed " .. out)
        end
    end
end

function task_ndf_info()
    local app = selected_or_error()
    local test = app.test or {}
    local function val(key, default)
        local env = os.getenv("TEST_" .. key:upper())
        if env and env ~= "" then return env end
        if test[key] ~= nil then return tostring(test[key]) end
        for _, line in ipairs(cfg_lines(path.join(ROOT, app.path))) do
            if line.key == "TEST_" .. key:upper() then return line.value end
        end
        return default
    end
    print("TEST_KIND=" .. val("kind", "example"))
    print("TEST_BOARD=" .. val("board", "devkit"))
    print("TEST_PASS=" .. val("pass", "=== unit: (\\d+)/(\\d+) passed ==="))
    print("TEST_TIMEOUT=" .. val("timeout", "60"))
    print("TEST_HOST=" .. val("host", ""))
    print("TEST_NOTE=" .. val("note", ""))
    print("TEST_ALLOW=" .. val("allow", ""))
    print("TEST_QUIET=" .. val("quiet", "0"))
end

function list_paths()
    return registry().list
end

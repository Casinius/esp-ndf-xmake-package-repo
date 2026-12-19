--!esp-ndf addon
--
-- where the real xtensa compiler and esptool are
--
-- The two-stage C/C++ front end (ndf_cc.py and the two `-gcc`/`-g++` scripts)
-- ships with this addon, but it is only a wrapper: the real compiler comes
-- from the xmake package `xtensa-esp-elf`, which the `esp-ndf` package depends
-- on.  Its install directory and the PATH the package exports are the normal
-- source; $NDF_XTENSA / --xtensa and the local Espressif installation remain
-- explicit overrides and the last resort (the in-tree build uses them).
--
-- @file        xtensa.lua
--

local config = import("core.project.config")
local project = import("core.project.project")

local SOC = "esp32s3"
-- the prefix of the compiler of this chip, e.g. xtensa-esp32s3-elf-
local DEFAULT_PREFIX = "xtensa-" .. SOC .. "-elf-"

-- `auto` is what xmake stores for an option it left unset
local function unset(v)
    return v == nil or v == "" or v == "auto"
end

-- one value of a package environment (xmake keeps them in arrays)
local function env1(envs, name)
    local v = envs and envs[name]
    if type(v) == "table" then v = v[1] end
    if v == nil or v == "" then return nil end
    return tostring(v)
end

-- the esp-ndf package of this project, nil until the project requires it
local function required()
    return project.required_package("esp-ndf")
end

-- the PATH the esp-ndf package exports: its own bin directory and the bin
-- directories of xtensa-esp-elf and esptool (xmake exports the envs of the
-- packages of the dependency chain)
local function package_paths()
    local pkg = required()
    if not pkg then return {} end
    return table.wrap((pkg:envs() or {}).PATH)
end

local function has(dir, program)
    return dir and dir ~= "" and os.isfile(path.join(dir, program))
end

-- the prefix of the real cross compiler, e.g. xtensa-esp32s3-elf-
--
-- `$NDF_GCC_PREFIX` wins (it is what the esp-ndf package exports, and what a
-- user can override), then the package env, then the prefix of this chip.
function prefix()
    local env = os.getenv("NDF_GCC_PREFIX")
    if not unset(env) then return env end

    local pkg = required()
    if pkg then
        local given = env1(pkg:envs(), "NDF_GCC_PREFIX")
        if given then return given end
    end
    return DEFAULT_PREFIX
end

-- the name of the real compiler, e.g. xtensa-esp32s3-elf-gcc
function gcc()
    return prefix() .. "gcc"
end

-- the installed xmake packages of the given name, e.g. xtensa-esp-elf
local function package_bindirs(name, program)
    local dirs = {}
    local home = os.getenv("HOME")
    if not home then return dirs end
    for _, file in ipairs(os.files(path.join(home, ".xmake/packages", name:sub(1, 1), name, "*/*/bin", program))) do
        table.insert(dirs, path.directory(file))
    end
    table.sort(dirs)
    return dirs
end

-- the Espressif tools installed by the in-tree build (the last resort)
local function espressif_bindirs(program)
    local dirs = {}
    local home = os.getenv("HOME")
    if not home then return dirs end
    for _, file in ipairs(os.files(path.join(home,
            ".espressif/tools/xtensa-esp-elf/*/xtensa-esp-elf/bin", program))) do
        table.insert(dirs, path.directory(file))
    end
    table.sort(dirs)
    return dirs
end

-- the bin directories of the esp-ndf package and its tool dependencies
function package_bindirs_from_project()
    local dirs = {}
    for _, dir in ipairs(package_paths()) do
        if dir and dir ~= "" then table.insert(dirs, dir) end
    end
    return dirs
end

-- get the bin directory of the real xtensa compiler
--
-- @param extra_paths the bin directories of the packages bound to the toolchain
function bindir(extra_paths)
    local program = gcc()

    -- the toolchain front end (ndf_cc.py) reads this too
    local env = os.getenv("NDF_XTENSA_BIN")
    if has(env, program) then return env end

    local root = os.getenv("NDF_XTENSA")
    if not unset(root) and has(path.join(root, "bin"), program) then
        return path.join(root, "bin")
    end

    local given = config.get("xtensa")
    if not unset(given) and has(path.join(given, "bin"), program) then
        return path.join(given, "bin")
    end

    for _, dir in ipairs(extra_paths or {}) do
        if has(dir, program) then return dir end
    end
    for _, dir in ipairs(package_bindirs_from_project()) do
        if has(dir, program) then return dir end
    end
    for _, dir in ipairs(package_bindirs("xtensa-esp-elf", program)) do
        if has(dir, program) then return dir end
    end
    for _, dir in ipairs(espressif_bindirs(program)) do
        if has(dir, program) then return dir end
    end
    -- the in-tree default, even if it does not exist: xmake reports the
    -- missing compiler with its own error
    return path.join(os.getenv("HOME") or "", ".espressif/tools/xtensa-esp-elf/esp-15.2.0_20251204/xtensa-esp-elf/bin")
end

-- find esptool (the esp-ndf/esptool package, $NDF_ESPTOOL, or PATH)
function esptool()
    local env = os.getenv("NDF_ESPTOOL")
    if not unset(env) and os.isfile(env) then return env end

    local given = config.get("esptool")
    if not unset(given) and os.isfile(given) then return given end

    -- the esptool package of the dependency chain (its bin directory is on
    -- the PATH the esp-ndf package exports)
    for _, dir in ipairs(package_bindirs_from_project()) do
        for _, name in ipairs({"esptool", "esptool.py"}) do
            local file = path.join(dir, name)
            if os.isfile(file) then return file end
        end
    end

    for _, dir in ipairs(path.splitenv(os.getenv("PATH") or "")) do
        for _, name in ipairs({"esptool", "esptool.py"}) do
            local file = path.join(dir, name)
            if os.isfile(file) then return file end
        end
    end

    local home = os.getenv("HOME")
    if home then
        local files = os.files(path.join(home, ".xmake/packages/e/esptool/*/*/bin/esptool"))
        if #files > 0 then
            table.sort(files)
            return files[#files]
        end
    end
    return nil
end

function chip()
    return SOC
end

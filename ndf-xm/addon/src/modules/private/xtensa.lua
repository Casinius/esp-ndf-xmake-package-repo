--!esp-ndf addon
--
-- where the real xtensa compiler and esptool are
--
-- The two-stage C/C++ front end (ndf_cc.py and the two `-gcc`/`-g++` scripts)
-- ships with this addon, but it is only a wrapper: the real compiler still
-- comes from the xmake package `xtensa-esp-elf` (its PATH is passed in by the
-- toolchain) or from the local Espressif installation which the in-tree build
-- uses.  NDF_XTENSA / --xtensa override both.
--
-- @file        toolchain.lua
--

local config = import("core.project.config")

local SOC = "esp32s3"
local GCC = "xtensa-esp32s3-elf-gcc"

-- `auto` is what xmake stores for an option it left unset
local function unset(v)
    return v == nil or v == "" or v == "auto"
end

local function has_gcc(dir)
    return dir and dir ~= "" and os.isfile(path.join(dir, GCC))
end

-- the installed xmake packages of the given name, e.g. xtensa-esp-elf
local function package_bindirs(name)
    local dirs = {}
    local home = os.getenv("HOME")
    if not home then return dirs end
    for _, file in ipairs(os.files(path.join(home, ".xmake/packages", name:sub(1, 1), name, "*/*/bin", GCC))) do
        table.insert(dirs, path.directory(file))
    end
    table.sort(dirs)
    return dirs
end

-- the Espressif tools installed by the in-tree build (the last resort)
local function espressif_bindirs()
    local dirs = {}
    local home = os.getenv("HOME")
    if not home then return dirs end
    for _, file in ipairs(os.files(path.join(home,
            ".espressif/tools/xtensa-esp-elf/*/xtensa-esp-elf/bin", GCC))) do
        table.insert(dirs, path.directory(file))
    end
    table.sort(dirs)
    return dirs
end

-- get the bin directory of the real xtensa compiler
--
-- @param extra_paths the bin directories of the packages bound to the toolchain
function bindir(extra_paths)
    -- the toolchain front end (ndf_cc.py) reads this too
    local env = os.getenv("NDF_XTENSA_BIN")
    if has_gcc(env) then return env end

    local root = os.getenv("NDF_XTENSA")
    if not unset(root) and has_gcc(path.join(root, "bin")) then
        return path.join(root, "bin")
    end

    local given = config.get("xtensa")
    if not unset(given) and has_gcc(path.join(given, "bin")) then
        return path.join(given, "bin")
    end

    for _, dir in ipairs(extra_paths or {}) do
        if has_gcc(dir) then return dir end
    end
    for _, dir in ipairs(package_bindirs("xtensa-esp-elf")) do
        if has_gcc(dir) then return dir end
    end
    for _, dir in ipairs(espressif_bindirs()) do
        if has_gcc(dir) then return dir end
    end
    -- the in-tree default, even if it does not exist: xmake reports the
    -- missing compiler with its own error
    return path.join(os.getenv("HOME") or "", ".espressif/tools/xtensa-esp-elf/esp-15.2.0_20251204/xtensa-esp-elf/bin")
end

-- find esptool (the xmake package, $NDF_ESPTOOL, or PATH)
function esptool()
    local env = os.getenv("NDF_ESPTOOL")
    if not unset(env) and os.isfile(env) then return env end

    local given = config.get("esptool")
    if not unset(given) and os.isfile(given) then return given end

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

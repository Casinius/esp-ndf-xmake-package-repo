--!esp-ndf addon
--
-- the esp-ndf cross toolchain (xtensa-esp32s3-elf)
--
-- The C/C++ compiler is the two-stage front end of the SDK: ndf-xtensa-gcc /
-- ndf-xtensa-g++ run ndf_cc.py, which compiles to assembly, writes the LBEG
-- loop register before every LOOP opcode and then assembles the result (the
-- ESP32-S3 quirk the tree documents in make/project.mk).  The real compiler
-- is still xtensa-esp32s3-elf-gcc: the toolchain passes its bin directory to
-- the front end through NDF_XTENSA_BIN.
--
-- Which compiler and where it is comes from the esp-ndf package: the package
-- depends on xtensa-esp-elf, exports NDF_GCC_PREFIX and puts the compiler bin
-- directory on the PATH.  private/xtensa.lua resolves it.
--
-- @note the front end is bound by the `app` rule, the project never sets it
--

toolchain("ndf")
    set_kind("standalone")
    set_homepage("https://github.com/cyan/esp-ndf")
    set_description("xtensa-esp32s3-elf for the esp-ndf bare-metal SDK")

    on_check(function (toolchain)
        import("@self.private.xtensa")

        -- the PATH of the packages bound to this toolchain: the esp-ndf
        -- package exports the bin directories of xtensa-esp-elf and esptool
        local paths = {}
        for _, pkg in ipairs(toolchain:packages() or {}) do
            local envs = pkg:envs()
            if envs and envs.PATH then
                table.join2(paths, envs.PATH)
            end
        end

        local gccname = xtensa.gcc()
        local bindir = xtensa.bindir(paths)
        if bindir and os.isfile(path.join(bindir, gccname)) then
            toolchain:config_set("bindir", bindir)
            return true
        end
        cprint("${dim}checking for %s ... ${color.nothing}${text.nothing}", gccname)
        return false
    end)

    on_load(function (toolchain)
        import("@self.private.xtensa")

        local prefix = xtensa.prefix()
        local gccname = prefix .. "gcc"
        local gxxname = prefix .. "g++"
        local bindir = toolchain:config("bindir") or xtensa.bindir()
        assert(bindir and os.isfile(path.join(bindir, gccname)),
            "esp-ndf: %s not found, install the esp-ndf package (xtensa-esp-elf), " ..
            "or set $NDF_XTENSA / `xmake f --xtensa=<dir>`", gccname)

        local gcc = path.join(bindir, gccname)
        local gxx = path.join(bindir, gxxname)
        local frontend = os.scriptdir()

        -- the two-stage front end, the names must end in -gcc/-g++ so that
        -- ndf_cc.py knows which real compiler to run
        toolchain:set("toolset", "cc", path.join(frontend, "ndf-xtensa-gcc"))
        toolchain:set("toolset", "cxx", path.join(frontend, "ndf-xtensa-g++"))
        -- everything else goes straight to the real compiler
        toolchain:set("toolset", "as", gcc)          -- .S is preprocessed by gcc
        toolchain:set("toolset", "ld", gxx, gcc)
        toolchain:set("toolset", "sh", gxx, gcc)
        toolchain:set("toolset", "ar", path.join(bindir, prefix .. "ar"))
        toolchain:set("toolset", "ranlib", path.join(bindir, prefix .. "ranlib"))
        toolchain:set("toolset", "strip", path.join(bindir, prefix .. "strip"))
        toolchain:set("toolset", "objcopy", path.join(bindir, prefix .. "objcopy"))
        toolchain:set("toolset", "mm", gcc)
        toolchain:set("toolset", "mxx", gxx)

        -- the front end finds the real compiler here
        toolchain:add("runenvs", "NDF_XTENSA_BIN", bindir)
        toolchain:add("runenvs", "NDF_XTENSA", path.directory(bindir))
        -- ... and names it with this prefix (it defaults to the esp32s3 one)
        toolchain:add("runenvs", "NDF_GCC_PREFIX", prefix)
    end)

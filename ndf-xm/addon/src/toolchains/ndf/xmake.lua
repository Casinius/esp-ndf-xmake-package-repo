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
-- @note the front end is bound by the `app` rule, the project never sets it
--

toolchain("ndf")
    set_kind("standalone")
    set_homepage("https://github.com/cyan/esp-ndf")
    set_description("xtensa-esp32s3-elf for the esp-ndf bare-metal SDK")

    on_check(function (toolchain)
        import("@self.private.xtensa")

        -- the PATH of the packages bound to this toolchain, e.g. xtensa-esp-elf
        -- from the P2 esp-ndf package
        local paths = {}
        for _, pkg in ipairs(toolchain:packages() or {}) do
            local envs = pkg:envs()
            if envs and envs.PATH then
                table.join2(paths, envs.PATH)
            end
        end

        local bindir = xtensa.bindir(paths)
        if bindir and os.isfile(path.join(bindir, "xtensa-esp32s3-elf-gcc")) then
            toolchain:config_set("bindir", bindir)
            return true
        end
        cprint("${dim}checking for xtensa-esp32s3-elf-gcc ... ${color.nothing}${text.nothing}")
        return false
    end)

    on_load(function (toolchain)
        import("@self.private.xtensa")

        local bindir = toolchain:config("bindir") or xtensa.bindir()
        assert(bindir and os.isfile(path.join(bindir, "xtensa-esp32s3-elf-gcc")),
            "esp-ndf: xtensa-esp32s3-elf-gcc not found, set $NDF_XTENSA or `xmake f --xtensa=<dir>`")

        local gcc = path.join(bindir, "xtensa-esp32s3-elf-gcc")
        local gxx = path.join(bindir, "xtensa-esp32s3-elf-g++")
        local frontend = os.scriptdir()

        -- the two-stage front end, the names must end in -gcc/-g++ so that
        -- ndf_cc.py knows which real compiler to run
        toolchain:set("toolset", "cc", path.join(frontend, "ndf-xtensa-gcc"))
        toolchain:set("toolset", "cxx", path.join(frontend, "ndf-xtensa-g++"))
        -- everything else goes straight to the real compiler
        toolchain:set("toolset", "as", gcc)          -- .S is preprocessed by gcc
        toolchain:set("toolset", "ld", gxx, gcc)
        toolchain:set("toolset", "sh", gxx, gcc)
        toolchain:set("toolset", "ar", path.join(bindir, "xtensa-esp32s3-elf-ar"))
        toolchain:set("toolset", "ranlib", path.join(bindir, "xtensa-esp32s3-elf-ranlib"))
        toolchain:set("toolset", "strip", path.join(bindir, "xtensa-esp32s3-elf-strip"))
        toolchain:set("toolset", "objcopy", path.join(bindir, "xtensa-esp32s3-elf-objcopy"))
        toolchain:set("toolset", "mm", gcc)
        toolchain:set("toolset", "mxx", gxx)

        -- the front end finds the real compiler here
        toolchain:add("runenvs", "NDF_XTENSA_BIN", bindir)
        toolchain:add("runenvs", "NDF_XTENSA", path.directory(bindir))
    end)

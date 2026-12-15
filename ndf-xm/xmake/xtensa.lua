-- esp-ndf toolchain: xtensa-esp32s3-elf, cross-compiling for the ESP32-S3.
--
-- The C/C++ front end is xmake/ndf-xtensa-gcc (xmake/ndf-xtensa-g++): it runs
-- the real compiler twice so that every LOOP opcode gets its LBEG register
-- written first (the S3 quirk documented in make/project.mk).  Everything else
-- (.S inputs, probes, --version, linking) goes straight to the real compiler.

toolchain("ndf-xtensa")
    set_kind("standalone")
    set_homepage("https://github.com/espressif/crosstool-NG")
    set_description("xtensa-esp32s3-elf for the esp-ndf bare-metal SDK")

    set_toolset("cc",  path.join(os.scriptdir(), "ndf-xtensa-gcc"))
    set_toolset("cxx", path.join(os.scriptdir(), "ndf-xtensa-g++"))

    on_load(function (toolchain)
        -- --xtensa=<dir> / $NDF_XTENSA / the toolchain the old make build used
        local root = os.getenv("NDF_XTENSA")
        if not root or root == "" then
            root = get_config("xtensa")
        end
        if not root or root == "" then
            root = path.join(os.getenv("HOME"),
                ".espressif/tools/xtensa-esp-elf/esp-15.2.0_20251204/xtensa-esp-elf")
        end
        local bindir = path.join(root, "bin")
        local gcc = path.join(bindir, "xtensa-esp32s3-elf-gcc")
        local gxx = path.join(bindir, "xtensa-esp32s3-elf-g++")
        local ar = path.join(bindir, "xtensa-esp32s3-elf-ar")
        toolchain:set("toolset", "as", gcc)          -- .S: preprocessed by gcc
        toolchain:set("ld", gxx, gcc)
        toolchain:set("sh", gxx, gcc)
        toolchain:set("ar", ar)
        toolchain:set("ranlib", path.join(bindir, "xtensa-esp32s3-elf-ranlib"))
        toolchain:set("strip", path.join(bindir, "xtensa-esp32s3-elf-strip"))
        toolchain:set("objcopy", path.join(bindir, "xtensa-esp32s3-elf-objcopy"))
        toolchain:set("mm", gcc)
        toolchain:set("mxx", gxx)
        -- the front end finds the real compiler here
        toolchain:add("runenvs", "NDF_XTENSA_BIN", bindir)
        toolchain:add("runenvs", "NDF_XTENSA", root)
    end)

-- esp-ndf: the toolchain package of the esp-ndf bare-metal SDK.
--
-- Same shape as packages/e/esp32-devel in xmake-repo: a `toolchain` kind
-- package that binds the cross compiler, the flash tool and the SDK payload,
-- and exports the environments the addon resolves its build from:
--
--   NDF_GCC_PREFIX   the prefix of the real cross gcc (xtensa-esp32s3-elf-)
--   NDF_SDK_DIR      the install directory of esp-ndf-sdk (the SDK tree),
--                    exported through this package from the library dependency
--   PATH             the bin directories of the dependencies, so that
--                    `xtensa-esp32s3-elf-gcc` and `esptool` resolve
--
-- It installs nothing itself; on_install only writes the environments, exactly
-- like esp32-devel.  The addon binds it with
--
--   add_requires("esp-ndf")
--   target:set("toolchains", "@addon/esp-ndf/ndf")
--   target:extraconf_set("toolchains", ..., {packages = "esp-ndf"})
--
-- and then reads the same values back from `project.required_package("esp-ndf")`.
--
-- The dependencies are the xmake-repo packages of the tools, so a user needs
-- no local Espressif installation:
--
--   xtensa-esp-elf  15.2.0   the crosstool-NG compiler (esp32s3 among others)
--   esptool         5.3.1    elf2image and write_flash
--   esp-ndf-sdk     0.1.0    the SDK sources (components/, xmake/, tools/)

package("esp-ndf")
    set_kind("toolchain")
    set_homepage("https://github.com/cyan/esp-ndf")
    set_description("The esp-ndf toolchain: xtensa-esp32s3-elf, esptool and the esp-ndf SDK sources")
    set_license("Apache-2.0")

    -- the SDK builds one chip today, the compiler of that chip is fixed
    local GCC_PREFIX = "xtensa-esp32s3-elf-"

    on_load(function (package)
        package:add("deps", "xtensa-esp-elf")
        package:add("deps", "esptool")
        package:add("deps", "esp-ndf-sdk")
    end)

    -- no platform filter: the package installs no files, it only exports the
    -- environments, so it is valid on every host
    on_install(function (package)
        package:addenv("NDF_GCC_PREFIX", GCC_PREFIX)
        -- NDF_SDK_DIR is not copied into this manifest on purpose: xmake
        -- exports the envs of the library dependency (esp-ndf-sdk) through
        -- its dependent package, so `esp-ndf:envs().NDF_SDK_DIR` is the SDK
        -- install directory of *this* project.  Freezing installdir() here
        -- would pin the path of the project that installed the package.
        -- the compiler and esptool come from the dependencies: put their bin
        -- directories on the PATH of everything bound to this package (the
        -- addon toolchain, the rule and the on_test below)
        for _, depname in ipairs({"xtensa-esp-elf", "esptool"}) do
            local dep = package:dep(depname)
            if dep then
                package:addenv("PATH", path.join(dep:installdir(), "bin"))
            end
        end
    end)

    on_test(function (package)
        os.vrunv(GCC_PREFIX .. "gcc", {"--version"})
        os.vrunv("esptool", {"version"})
    end)

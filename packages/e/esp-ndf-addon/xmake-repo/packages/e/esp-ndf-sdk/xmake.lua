-- esp-ndf-sdk: the sources of the esp-ndf bare-metal SDK, as an xmake package.
--
-- The package is the SDK payload an external project needs: the engine and the
-- sources it compiles (components/), the xmake helpers (xmake/), the python
-- tools (tools/) and the board table (boards.json).  It is deliberately not
-- the whole repository: the 138 in-tree applications, the addon
-- (esp-ndf-addon/) and the build directories stay outside the payload.
--
--   add_requires("esp-ndf")               -- the toolchain package depends on this
--   NDF_SDK_DIR = <package installdir>    -- exported by this package
--
-- The install directory is exactly what an external project hands to
-- `$NDF_SDK_DIR/xmake/engine.lua`, so the package and the in-tree build
-- produce the same images from the same sources.
--
-- Release source:
--
--   https://github.com/cyan/esp-ndf/releases/download/v$(version)/esp-ndf-sdk-$(version).tar.gz
--
-- The tarball holds the same entries at its root:
--
--   components/  xmake/  tools/  boards.json  LICENSE
--
-- @note the checksum below is a placeholder until P3 publishes the tarball.
--       To fill it in:
--
--         curl -L -o esp-ndf-sdk-0.1.0.tar.gz \
--             https://github.com/cyan/esp-ndf/releases/download/v0.1.0/esp-ndf-sdk-0.1.0.tar.gz
--         sha256sum esp-ndf-sdk-0.1.0.tar.gz
--
-- Dev override (this machine, no network): set $NDF_SDK_DEVDIR to a working
-- tree, and the package installs from that directory instead of downloading:
--
--   NDF_SDK_DEVDIR=/path/to/esp-ndf-sdk xmake f --board=devkit
--
-- The entries are then symlinked into the install directory, so an edit in the
-- tree is picked up by the next build.  This is a development convenience, not
-- a release feature: users get the tarball, and NDF_SDK_DEVDIR is never read
-- outside this package (it cannot leak into a project's SDK resolution).

package("esp-ndf-sdk")
    set_kind("library")
    set_homepage("https://github.com/cyan/esp-ndf")
    set_description("The esp-ndf bare-metal SDK sources (components/, xmake/, tools/)")
    set_license("MIT")

    add_urls("https://github.com/cyan/esp-ndf/releases/download/v$(version)/esp-ndf-sdk-$(version).tar.gz",
             "https://github.com/cyan/esp-ndf.git")
    add_versions("0.1.0", "0000000000000000000000000000000000000000000000000000000000000000")

    -- dev-only: install from the working tree, without touching the network.
    -- The `sourcedir` value makes xmake run on_install in that directory, and
    -- clearing the urls keeps it from fetching the release tarball at all
    -- (an empty url list also makes the package a "source embed" one, which
    -- xmake installs into the project's build/.packages).
    -- dev: the repository of a working tree sits next to the SDK tree
    -- (esp-ndf-addon/xmake-repo/... and esp-ndf-sdk/), so the checkout is found
    -- without any environment variable: walk up from this package file and use
    -- the first sibling that looks like the SDK (components/ + xmake/engine.lua).
    local function find_dev_sdk()
        local dir = os.scriptdir()
        for _ = 1, 8 do
            dir = path.directory(dir)
            local parent = path.directory(dir)
            for _, name in ipairs({"esp-ndf-sdk", "ndf-xm"}) do
                local sdk = path.join(parent, name)
                if os.isfile(path.join(sdk, "xmake", "engine.lua")) and
                   os.isdir(path.join(sdk, "components")) then
                    return sdk
                end
            end
            if not dir or dir == "" then break end
        end
    end

    on_source(function (package)
        local devdir = os.getenv("NDF_SDK_DEVDIR")
        if not (devdir and devdir ~= "") then
            devdir = find_dev_sdk()
        end
        if devdir and devdir ~= "" and os.isdir(path.absolute(devdir)) then
            package:set("sourcedir", path.absolute(devdir))
            package:set("urls", {})
        end
    end)

    on_install(function (package)
        local installdir = package:installdir()
        local sourcedir = package:sourcedir()
        -- the payload: the engine, the sources it compiles and the tools; the
        -- applications and the addon are not part of it
        --
        -- it is always a real copy, also in dev: a symlink farm would make the
        -- compiler open SDK headers through build/.packages/<hash>/..., and
        -- anything that embeds __FILE__ (the ETL's error strings do) would then
        -- differ from the in-tree build at the same settings.  Editing the SDK
        -- tree needs `xmake require --uninstall esp-ndf-sdk` (or a fresh build
        -- dir) to refresh the copy.
        for _, name in ipairs({"components", "xmake", "tools", "boards.json", "LICENSE"}) do
            local dst = path.join(installdir, name)
            if os.isdir(dst) or os.isfile(dst) then
                os.tryrm(dst)
            end
            if sourcedir then
                os.cp(path.join(sourcedir, name), installdir)
            else
                -- release: copy the extracted tarball out
                os.cp(name, installdir)
            end
        end
        -- the addon resolves the SDK tree from this, like esp32-devel does
        -- with ESP32_SDK_DIR
        package:addenv("NDF_SDK_DIR", installdir)
    end)

    on_test(function (package)
        local installdir = package:installdir()
        assert(os.isfile(path.join(installdir, "xmake", "engine.lua")))
        assert(os.isfile(path.join(installdir, "xmake", "ndf.lua")))
        assert(os.isfile(path.join(installdir, "components", "soc", "esp32s3", "link.ld.in")))
        assert(os.isfile(path.join(installdir, "tools", "mkpart.py")))
        assert(os.isfile(path.join(installdir, "tools", "mkunwind.py")))
        assert(os.isfile(path.join(installdir, "boards.json")))
    end)

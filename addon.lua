-- esp-ndf: the xmake addon of the esp-ndf bare-metal SDK.
--
-- It provides the cross toolchain, the application rule, the options and the
-- project templates of the esp-ndf boards, the same way the esp32-devel addon
-- does for esp-idf.
--
--   xmake addon --install /path/to/esp-ndf
--   xmake create -t ndf.blink -l c myapp && cd myapp
--   xmake f --board=devkit
--   xmake
--
-- The SDK, the cross compiler and esptool are xmake packages: a project
-- requires `esp-ndf`, which depends on `xtensa-esp-esp-elf`, `esptool` and
-- `esp-ndf-sdk` (packages/ in this tree, published to xmake-repo in P3).
-- No environment variable is needed; a dev tree registers its local repository
-- through $NDF_ADDON_DIR and installs the SDK payload from the tree through
-- $NDF_SDK_DEVDIR.
--
-- The payload lives in esp-ndf-addon/src/.  The addon manifest in that
-- directory (esp-ndf-addon/addon.lua) remains the payload manifest for local
-- development; this root manifest only makes the repository directly
-- installable with `xmake addon --install <repo-url or repo dir>`.

addon("esp-ndf")
    set_description("The esp-ndf development addon, it provides the toolchain, the build rule, the options and the project templates of the esp-ndf boards.")
    set_homepage("https://github.com/cyan/esp-ndf")
    set_license("MIT")
    set_sourcedir("esp-ndf-addon/src")

    -- xmake monitor/xmake run open the serial console through the serial module
    -- of this addon (P2 also binds the esp-ndf package, @see PACKAGING.md)
    add_deps("serial-tools")

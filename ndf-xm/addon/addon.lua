-- esp-ndf: the xmake addon of the esp-ndf bare-metal SDK.
--
-- It provides the cross toolchain, the application rule, the options and the
-- project templates of the esp-ndf boards, the same way the esp32-devel addon
-- does for esp-idf.
--
--   xmake addon --install /path/to/ndf-xm/addon
--   xmake create -t ndf.blink -l c myapp && cd myapp
--   xmake f --board=devkit
--   xmake
--
-- The SDK, the cross compiler and esptool are xmake packages: a project
-- requires `esp-ndf`, which depends on `xtensa-esp-elf`, `esptool` and
-- `esp-ndf-sdk` (addon/xmake-repo/packages in this tree, published to
-- xmake-repo in P3).  No environment variable is needed; a dev tree registers
-- its local repository through $NDF_ADDON_DIR and installs the SDK payload
-- from the tree through $NDF_SDK_DEVDIR.
--
-- The payload lives in src/, so the addon repository can also keep the local
-- package repository, tests and documents next to it.

addon("esp-ndf")
    set_description("The esp-ndf development addon, it provides the toolchain, the build rule, the options and the project templates of the esp-ndf boards.")
    set_homepage("https://github.com/cyan/esp-ndf")
    set_license("Apache-2.0")
    set_sourcedir("src")

    -- xmake monitor/xmake run open the serial console through the serial module
    -- of this addon (P2 also binds the esp-ndf package, @see PACKAGING.md)
    add_deps("serial-tools")

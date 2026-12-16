-- esp-ndf: the xmake addon of the esp-ndf bare-metal SDK.
--
-- It provides the cross toolchain, the application rule, the options and the
-- project templates of the esp-ndf boards, the same way the esp32-devel addon
-- does for esp-idf.
--
--   xmake addon --install /path/to/ndf-xm/addon
--   xmake create -t ndf.blink -l c myapp && cd myapp
--   NDF_SDK_DIR=/path/to/ndf-xm xmake f --board=devkit
--   NDF_SDK_DIR=/path/to/ndf-xm xmake
--
-- The payload lives in src/, so the addon repository can also keep tests and
-- documents next to it.

addon("esp-ndf")
    set_description("The esp-ndf development addon, it provides the toolchain, the build rule, the options and the project templates of the esp-ndf boards.")
    set_homepage("https://github.com/cyan/esp-ndf")
    set_license("Apache-2.0")
    set_sourcedir("src")

    -- xmake monitor/xmake run open the serial console through the serial module
    -- of this addon (P2 also binds the esp-ndf package, @see PACKAGING.md)
    add_deps("serial-tools")

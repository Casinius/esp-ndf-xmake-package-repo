-- an application outside the SDK tree, built with the esp-ndf addon.
--
-- It is a copy of examples/system/rtc_hold (a plain application: no SDK
-- component, no defs, the default stack sizes): the images must be
-- byte-identical to the in-tree build.
--
-- This is the no-environment-variable flow of P2: the SDK, the compiler and
-- esptool come from the esp-ndf xmake package, which depends on
-- xtensa-esp-elf, esptool and esp-ndf-sdk.  A dev tree registers its local
-- package repository; once the packages are published (P3) the two lines
-- below are not needed at all and the project is just:
--
--   add_addons("esp-ndf")
--   includes("@addon/esp-ndf/config")
--
--   $ xmake f --board=devkit
--   $ xmake
--   $ cmp build/app.bin <esp-ndf-sdk>/examples/system/rtc_hold/build/app.bin
--
-- Dev only: NDF_ADDON_DIR points at the addon repository of a working tree
-- (the directory that holds xmake-repo/), NDF_SDK_DEVDIR at the SDK tree the
-- package installs its payload from (`tests/run.sh` exports both).
--
local addondir = os.getenv("NDF_ADDON_DIR")
if addondir and addondir ~= "" then
    add_repositories("esp-ndf-local " .. path.join(path.absolute(addondir), "xmake-repo"))
end

add_addons("esp-ndf")

includes("@addon/esp-ndf/config")

target("rtc_hold")
    add_rules("@addon/esp-ndf/app", {})
    add_files("*.c")

-- an application outside the SDK tree, built with the esp-ndf addon.
--
-- It is a copy of examples/rf_lab/rf_afc: main.c, ndf_config.h.
-- Its apps.json entry (and its app.cfg, when it has one) is the source of
-- the parameters below:
-- AFC: lock our LO to a reference transmitter (D0: tone at LO 2437 MHz +
-- 2 MHz) with the public RF API.
-- The images must be byte-identical to the in-tree build.
--
--   export NDF_SDK_DIR=/path/to/esp-ndf-sdk
--   xmake f --board=devkit
--   xmake
--   cmp build/app.bin $NDF_SDK_DIR/examples/rf_lab/rf_afc/build/app.bin
--
add_addons("esp-ndf")

includes("@addon/esp-ndf/config")

target("rf_afc")
    add_rules("@addon/esp-ndf/app", {})
    add_files("*.c")

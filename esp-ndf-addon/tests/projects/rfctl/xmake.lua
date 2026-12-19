-- an application outside the SDK tree, built with the esp-ndf addon.
--
-- It is a copy of examples/rf/rfctl: main.c, app.cfg.
-- Its apps.json entry (and its app.cfg, when it has one) is the source of
-- the parameters below:
-- the radio driven by line commands over the console, for host-scripted
-- measurements (tools/rf/rfhost.py).
-- The images must be byte-identical to the in-tree build.
--
--   export NDF_SDK_DIR=/path/to/esp-ndf-sdk
--   xmake f --board=devkit
--   xmake
--   cmp build/app.bin $NDF_SDK_DIR/examples/rf/rfctl/build/app.bin
--
add_addons("esp-ndf")

includes("@addon/esp-ndf/config")

target("rfctl")
    add_rules("@addon/esp-ndf/app", {
        xip = "all",
        stack1 = 4096,
        extra_includes = {"components/drivers/rf"},
    })
    add_files("*.c")

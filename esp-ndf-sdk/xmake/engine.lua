-- esp-ndf on xmake: the external-project entry point of the engine.
--
-- The in-tree xmake.lua drives xmake/ndf.lua from apps.json.  An external
-- project (the esp-ndf addon) resolves its own configuration and imports this
-- module from the SDK tree:
--
--   local engine = import("engine", {rootdir = path.join(sdkdir, "xmake")})
--   engine.configure(target, {dir = projectdir(), sdk_dir = sdkdir, ...})
--
-- configure() takes a plain table instead of an apps.json entry; prepare(),
-- link() and images() are the same steps the in-tree build runs.  Both paths
-- share the source lists, the flags, the linker script and the image code in
-- xmake/ndf.lua, so the images of an external project are byte-identical to
-- the in-tree ones for the same configuration.

local ndf = import("ndf", {rootdir = os.scriptdir()})

-- configure the target, @see ndf.engine_configure()
function configure(target, cfg)
    return ndf.engine_configure(target, cfg)
end

-- called from the rule's before_build
function prepare(target)
    return ndf.engine_prepare(target)
end

-- called from the rule's on_link
function link(target)
    return ndf.engine_link(target)
end

-- called from the rule's after_build (app.bin, xip.bin, ota.bin, loader, rtcboot)
function images(target)
    return ndf.engine_images(target)
end

-- the esptool write_flash command (program, argv) of a configured target
function flash_argv(target, opt)
    return ndf.engine_flash_argv(target, opt)
end

-- compile_commands.json for clangd, written next to the external project
function clangd(target)
    return ndf.engine_clangd(target)
end

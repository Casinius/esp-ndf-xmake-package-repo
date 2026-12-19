--!esp-ndf addon
--
-- the supported boards and their flash layout
--
-- The esp-ndf SDK builds one chip today (ESP32-S3); a board only names the
-- flash image parameters and the default serial port.  `xmake f --board=xxx`
-- selects it, the app rule reads it back here.
--
-- @file        board.lua
--

local config = import("core.project.config")
local json = import("core.base.json")

-- @note the offsets are the ones of the esp-ndf fast-boot image:
--   0x0 loader, 0x1000 rtcboot, 0x2000 app, XIP_ADDR xip.bin, PART_TABLE_ADDR partitions
local BOARDS = {
    devkit = {
        arch       = "xtensa",
        chip       = "esp32s3",
        flash_mode = "dio",
        flash_freq = "80m",
        flash_size = "8MB",
        app_offset = "0x2000",
    },
    box3 = {
        arch       = "xtensa",
        chip       = "esp32s3",
        flash_mode = "dio",
        flash_freq = "80m",
        flash_size = "8MB",
        app_offset = "0x2000",
    },
}

-- get all the supported board names
function names()
    local names = table.keys(BOARDS)
    table.sort(names)
    return names
end

-- get the information of the given board
function info(name)
    return BOARDS[name]
end

-- get the name and the information of the current board, `xmake f --board=xxx`
function current()
    local name = config.get("board") or "devkit"
    local boardinfo = BOARDS[name]
    assert(boardinfo, "unsupported board(%s), supported boards: %s",
           name, table.concat(names(), ", "))
    return name, boardinfo
end

-- the default serial port of the SDK's boards.json, used by flash/monitor when
-- the user did not pass --port
function default_port(sdkdir)
    local data = io.readfile(path.join(sdkdir, "boards.json"))
    if not data then return nil end
    local boards = json.decode(data)
    local name = config.get("board") or "devkit"
    return boards[name] or boards.devkit
end

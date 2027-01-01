-- Bytes of the game as hexadecimal text, such as "8A 44 24 04".

local ffi = require "ffi"
local core = require "restomod.core"

local bytes = {}

function bytes.from_hex(hex)
    return (hex:gsub("%s+", ""):gsub("%x%x", function(b) return string.char(tonumber(b, 16)) end))
end

local function to_hex(text)
    return (text:gsub(".", function(c) return ("%02X "):format(c:byte()) end):sub(1, -2))
end

-- Returns the bytes if they are at the address. Otherwise this is an error of the script that called the caller.
function bytes.check(address, hex, what)
    local want = bytes.from_hex(hex)
    -- With another version of the game, the address can be outside of its memory.
    if not core.readable(address, #want) then
        error(("%s at 0x%X: the game has no memory there"):format(what, address), 3)
    end
    local have = ffi.string(ffi.cast("const char *", address), #want)
    if have ~= want then
        error(("%s at 0x%X: expected %s, found %s"):format(what, address, to_hex(want), to_hex(have)), 3)
    end
    return want
end

return bytes

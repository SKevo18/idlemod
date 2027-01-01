-- Reads and changes the memory of the game.

local ffi = require "ffi"
local bytes = require "restomod.bytes"
local core = require "restomod.core"
local undo = require "restomod.undo"

local memory = {}

-- Replaces code or constants. `old` is what must be there now, and anything else is an error.
function memory.patch(address, old, new)
    local before, after = bytes.check(address, old, "patch"), bytes.from_hex(new)
    if #before ~= #after then error(("patch at 0x%X: old and new differ in length"):format(address), 2) end
    if not core.write(address, after) then error(("patch at 0x%X: cannot write"):format(address), 2) end
    undo.add(function() core.write(address, before) end)
end

-- Several patches as one switch. Returns a function that puts them in with true and takes them out with false. All of
-- them are checked now, so a wrong one fails before the game runs.
function memory.patches(list)
    local checked, on = {}, false
    for i, patch in ipairs(list) do
        local before, after = bytes.check(patch[1], patch[2], "patch"), bytes.from_hex(patch[3])
        if #before ~= #after then error(("patch at 0x%X: old and new differ in length"):format(patch[1]), 2) end
        checked[i] = {patch[1], before, after}
    end
    local function set(state)
        if state == on then return end
        on = state
        for _, patch in ipairs(checked) do core.write(patch[1], patch[state and 3 or 2]) end
    end
    undo.add(function() set(false) end)
    return set
end

-- Follows pointers of the game: takes the one at `address`, adds the next offset, and so on. Returns a pointer to a
-- value of the C type, or nil if one of the pointers is null.
function memory.follow(ctype, address, ...)
    local at = ffi.cast("uint8_t *", address)
    for i = 1, select("#", ...) do
        at = ffi.cast("uint8_t **", at)[0]
        if at == nil then return nil end
        at = at + select(i, ...)
    end
    return ffi.cast(ffi.typeof("$ *", ffi.typeof(ctype)), at)
end

return memory

-- Moorhuhnjagd, the first Moorhuhn.
-- The exe has no symbols, so all names here come from reading its code.

local ffi = require "ffi"
local bit = require "bit"

local mh1 = {name = "Moorhuhnjagd"}

mh1.symbols = {
    -- moves everything that flies, falls or turns; runs once per frame of a round
    move = {0x4047F0, "void (__cdecl *)(void)", "83 EC 08 53 56 57 33 DB"},
}

ffi.cdef [[
#pragma pack(push, 1)
typedef struct {
    uint8_t _0[0x10];
    float x, y;             /* on the screen */
    int32_t layer;          /* of the landscape: chickens are 2 (close), 3 or 4 (far) */
    uint8_t _1C[0x38 - 0x1C];
    int32_t width, height;
    uint8_t _40[0x4C - 0x40];
    int32_t points;
    int32_t state;          /* 0 to 3 is a flying chicken */
    int32_t _54;
    void *picture;          /* null in a free place of the list */
} mh1_object;
#pragma pack(pop)
]]

mh1.objects = ffi.cast("mh1_object *", 0x457C80)  -- 32 of them
mh1.score = ffi.cast("int32_t *", 0x457C64)
mh1.used_shells = ffi.cast("int32_t *", 0x454C78)
mh1.frame_time = ffi.cast("float *", 0x457770)    -- how many milliseconds the last frame took
mh1.crosshair = ffi.cast("int32_t *", 0x44D4CC)   -- x and y of its upper left corner; it has 32 x 32 pixels
mh1.target = ffi.cast("int32_t *", 0x457BD0)      -- number of the object at the crosshair, or -1

-- The number of the flying chicken on the screen that is closest to the crosshair, or nil.
function mh1.nearest_chicken()
    local nearest, distance = nil, math.huge
    for i = 0, 31 do
        local o = mh1.objects[i]
        if o.picture ~= nil and o.state >= 0 and o.state <= 3 and o.layer >= 2 then
            local x, y = o.x + o.width / 2, o.y + o.height / 2
            local d = (x - mh1.crosshair[0] - 16) ^ 2 + (y - mh1.crosshair[1] - 16) ^ 2
            if x > 0 and x < 640 and d < distance then nearest, distance = i, d end
        end
    end
    return nearest
end

mh1.speed = 1  -- of everything that flies, falls or turns
idlemod.hook(mh1.symbols.move, function(original)
    local time = mh1.frame_time[0]
    mh1.frame_time[0] = time * mh1.speed
    original()
    mh1.frame_time[0] = time
end)

-- The round keeps the time that is left in a variable on its stack, which is out of reach. But it subtracts the frame
-- time from memory once per frame, and that can come from here.
local step, frozen, added = ffi.new("float[1]"), false, 0
local own_step = idlemod.patches{
    {0x407B18, "D8 25 70 77 45 00", "D8 25 " .. bit.tohex(bit.bswap(tonumber(ffi.cast("uintptr_t", step))))},
}
function mh1.freeze_time(on)
    frozen = on
    own_step(on)
end
function mh1.add_time(seconds) added = added + seconds end
idlemod.on_frame(function()
    step[0] = 0
    if added > 0 then step[0], added = (frozen and 0 or mh1.frame_time[0]) - added * 1000, 0 end
    own_step(frozen or step[0] ~= 0)
end)

return mh1

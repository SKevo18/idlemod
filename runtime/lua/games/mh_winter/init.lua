-- Moorhuhn Winter.
-- The exe has no symbols, so all names here come from reading its code.

local ffi = require "ffi"
local bit = require "bit"

local winter = {name = "Moorhuhn Winter"}

winter.symbols = {
    -- looks what the shot of this frame hits; runs once per frame of a round
    check_shot = {0x403B80, "void (__cdecl *)(void)", "53 56 C7 05 F8 0D 45 00"},
    -- target, points; adds the points and shows them at the target
    give_points = {0x407D30, "void *(__cdecl *)(void *, int)", "A1 D0 A2 47 00 83 EC 18"},
}

ffi.cdef [[
#pragma pack(push, 1)
typedef struct {
    int16_t kind;         /* 1 is a chicken */
    uint16_t flags;       /* 0 in a free place of the list */
    int16_t state;        /* a chicken flies in 1 and 2 and falls in 3 */
    int16_t _6;
    int32_t x, y;         /* in the landscape, 65536 is a pixel */
    int32_t speed_x, speed_y;
    int16_t _18;
    int16_t layer;        /* of the landscape, 0 is the closest */
    uint8_t _1C[0x44 - 0x1C];
    void (__cdecl *on_hit)(void *);
    uint8_t _48[0x94 - 0x48];
} winter_object;
typedef struct {
    uint8_t _0[8];
    int32_t x, y;         /* of the crosshair */
    int32_t _10;
    int32_t score, shells, special_shells, max_shells;
} winter_player;
#pragma pack(pop)
]]

winter.objects = ffi.cast("winter_object *", 0x450F90)  -- 1000 of them
winter.player = ffi.cast("winter_player *", 0x47DE28)
winter.time = ffi.cast("int32_t *", 0x487BD0)           -- 65536 is a second

local screen = ffi.cast("int32_t *", 0x47A2C8)          -- 0 title, 1 round, 2 and 3 highscores, 4 boss screen
local clicked = ffi.cast("int32_t *", 0x47A2AC)
local target = ffi.cast("winter_object **", 0x450DF0)
local scroll = ffi.cast("int32_t *", 0x479C50)          -- two numbers for each layer, the first is its position

function winter.in_round() return screen[0] == 1 end

-- The flying chicken on the screen that is closest to the crosshair, or nil.
function winter.nearest_chicken()
    local nearest, distance = nil, math.huge
    for i = 0, 999 do
        local o = winter.objects[i]
        if o.flags ~= 0 and o.kind == 1 and (o.state == 1 or o.state == 2) then
            local x, y = o.x / 65536 - scroll[o.layer * 2], o.y / 65536
            local d = (x - winter.player.x) ^ 2 + (y - winter.player.y) ^ 2
            if x > 0 and x < 640 and y > 0 and y < 480 and d < distance then nearest, distance = o, d end
        end
    end
    return nearest
end

-- slow_chickens(true) lets the chickens fly at a quarter of their speed. They fly in circles or straight. The step on a
-- circle is divided by 2^8. The straight one is multiplied by a number that other code uses too, so it gets its own.
winter.quarter = ffi.new("double[1]", ffi.cast("double *", 0x4371C0)[0] / 4)
winter.slow_chickens = idlemod.patches{
    {0x4076C3, "C1 F8 08", "C1 F8 0A"},
    {0x40777F, "DC 0D C0 71 43 00",
     "DC 0D " .. bit.tohex(bit.bswap(tonumber(ffi.cast("uintptr_t", winter.quarter))))},
}

-- on_points(function(target, points) return other_points end): a hit gives points
local points = idlemod.event()
winter.on_points = points.add
idlemod.hook(winter.symbols.give_points, function(original, target, value)
    return original(target, points.fire(ffi.cast("winter_object *", target), value))
end)

-- on_miss(function() end): a shot hit nothing but the landscape
local miss = idlemod.event()
winter.on_miss = miss.add
idlemod.hook(winter.symbols.check_shot, function(original)
    original()
    if clicked[0] ~= 0 and winter.player.shells > 0 and target[0] == nil then miss.fire() end
end)

return winter

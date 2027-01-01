-- Moorhuhn 3.
-- The exe has no symbols, so all names here come from reading its code.

local ffi = require "ffi"

local mh3 = {name = "Moorhuhn 3"}

mh3.symbols = {
    -- looks what the shot of this frame hits; runs once per frame of a round
    check_shot = {0x403760, "void (__cdecl *)(void)", "53 56 C7 05 34 83 48 00"},
    -- target, points; adds the points and shows them at the target
    give_points = {0x407CC0, "void *(__cdecl *)(void *, int)", "83 EC 1C A1 F0 F0 48 00"},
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
    uint8_t _1C[0x4C - 0x1C];
    void (__cdecl *on_hit)(void *);
    int32_t is_lesshuhn;  /* the chicken that costs points */
    uint8_t _54[0xA0 - 0x54];
} mh3_object;
typedef struct {
    uint8_t _0[8];
    int32_t x, y;         /* of the crosshair */
    int32_t _10;
    int32_t score, shells, weapon, max_shells;
} mh3_player;
#pragma pack(pop)
]]

mh3.objects = ffi.cast("mh3_object *", 0x4610A0)   -- 1000 of them
mh3.player = ffi.cast("mh3_player *", 0x4ACC48)
mh3.time = ffi.cast("int32_t *", 0x4ACD68)         -- 65536 is a second
mh3.slow_time = ffi.cast("int32_t *", 0x48ECD8)    -- how long the event SLOWMO still lasts
mh3.auto_gun = ffi.cast("int32_t *", 0x48ECFC)     -- 1 while the crosshair that shoots by itself is there

local screen = ffi.cast("int32_t *", 0x48F0E8)     -- 0 title, 1 round, 2 and 3 highscores, 4 boss screen
local clicked = ffi.cast("int32_t *", 0x48EF2C)
local target = ffi.cast("mh3_object **", 0x488320)
local scroll = ffi.cast("int32_t *", 0x48CBDC)     -- two numbers for each layer, the first is its position

function mh3.in_round() return screen[0] == 1 end

-- The flying chicken on the screen that is closest to the crosshair, or nil.
function mh3.nearest_chicken()
    local nearest, distance = nil, math.huge
    for i = 0, 999 do
        local o = mh3.objects[i]
        if o.flags ~= 0 and o.kind == 1 and (o.state == 1 or o.state == 2) and o.is_lesshuhn == 0 then
            local x, y = o.x / 65536 - scroll[o.layer * 2], o.y / 65536
            local d = (x - mh3.player.x) ^ 2 + (y - mh3.player.y) ^ 2
            if x > 0 and x < 640 and y > 0 and y < 480 and d < distance then nearest, distance = o, d end
        end
    end
    return nearest
end

-- on_points(function(target, points) return other_points end): a hit gives points
local points = restomod.event()
mh3.on_points = points.add
restomod.hook(mh3.symbols.give_points, function(original, target, value)
    return original(target, points.fire(ffi.cast("mh3_object *", target), value))
end)

-- on_miss(function() end): a shot hit nothing but the landscape
local miss = restomod.event()
mh3.on_miss = miss.add
restomod.hook(mh3.symbols.check_shot, function(original)
    original()
    if clicked[0] ~= 0 and mh3.player.shells > 0 and target[0] == nil then miss.fire() end
end)

return mh3

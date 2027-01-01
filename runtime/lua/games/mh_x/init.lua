-- Moorhuhn X.
-- The exe has no symbols, so all names here come from reading its code.

local ffi = require "ffi"
local bit = require "bit"

local mhx = {name = "Moorhuhn X"}

mhx.symbols = {
    -- looks what the shot of this frame hits; runs once per frame of a round
    check_shot = {0x404530, "void (__cdecl *)(void)", "A1 D0 0D 56 00 53 56 83 F8 02"},
    -- target, points, distance of the number from the target; adds the points and shows them
    give_points = {0x40FFF0, "void *(__cdecl *)(void *, int, int, int)", "A1 68 19 56 00 83 EC 2C"},
    -- points; adds them without a number at a target
    add_points = {0x40DEB0, "void (__cdecl *)(int)", "8B 0D 10 0E 56 00 56 8B 35"},
    -- the big gun comes up; the next click fires it and hits every chicken on the screen for some seconds
    get_big_gun = {0x412190, "void *(__cdecl *)(void)", "56 57 6A 35 E8 67 AF 00 00"},
}

ffi.cdef [[
#pragma pack(push, 1)
typedef struct {
    int16_t kind;         /* 1 is a flying chicken, 0x18 one on the ground */
    uint16_t flags;       /* 0 in a free place of the list */
    int16_t state;        /* a chicken flies in 1 and 2 and falls in 3 */
    int16_t _6;
    int32_t x, y;         /* in the landscape, 65536 is a pixel */
    int32_t speed_x, speed_y;
    int16_t _18;
    int16_t layer;        /* of the landscape, 0 is the closest */
    uint8_t _1C[0x50 - 0x1C];
    void (__cdecl *on_hit)(void *);
    uint8_t _54[0xEC - 0x54];
} mhx_object;
typedef struct {
    uint8_t _0[8];
    int32_t x, y;         /* of the crosshair */
    int32_t _10;
    int32_t score;        /* the game ends if this changes without add_points */
    int32_t shells, _1C, max_shells;
} mhx_player;
#pragma pack(pop)
]]

mhx.objects = ffi.cast("mhx_object *", 0x468CF8)  -- 1000 of them
mhx.player = ffi.cast("mhx_player *", 0x576060)
mhx.time = ffi.cast("int32_t *", 0x581E9C)            -- 65536 is a second

local screen = ffi.cast("int32_t *", 0x561830)         -- 0 title, 1 round, 2 and 3 highscores, 4 boss screen
local clicked = ffi.cast("int32_t *", 0x561800)
local target = ffi.cast("mhx_object **", 0x468B6C)
local scroll = ffi.cast("int32_t *", 0x4AC668)         -- two numbers for each layer, the first is its position
local level = ffi.cast("int32_t *", 0x4AFDAC)          -- 1, or 2 where the landscape does not scroll
local edition = ffi.cast("int32_t *", 0x45C71C)        -- 1 XS, 2 XL, 3 XXL; XS has no big gun
local has_big_gun = ffi.cast("int32_t *", 0x4AFDEC)
local big_gun = ffi.cast("int32_t *", 0x560DD0)        -- 2 while it fires

function mhx.in_round() return screen[0] == 1 end

mhx.add_points = idlemod.func(mhx.symbols.add_points)

-- The living chicken on the screen that is closest to the crosshair, or nil.
function mhx.nearest_chicken()
    local nearest, distance = nil, math.huge
    for i = 0, 999 do
        local o = mhx.objects[i]
        if o.flags ~= 0 and (o.kind == 1 and (o.state == 1 or o.state == 2) or o.kind == 0x18 and o.state == 4) then
            local x, y = o.x / 65536 - (level[0] == 2 and 0 or scroll[o.layer * 2]), o.y / 65536
            local d = (x - mhx.player.x) ^ 2 + (y - mhx.player.y) ^ 2
            if x > 0 and x < 800 and y > 0 and y < 600 and d < distance then nearest, distance = o, d end
        end
    end
    return nearest
end

-- slow_chickens(true) lets the chickens fly at a quarter of their speed. Their step is multiplied by a number that
-- other code uses too, so it gets its own.
mhx.quarter = ffi.new("double[1]", ffi.cast("double *", 0x455228)[0] / 4)
local address = bit.tohex(bit.bswap(tonumber(ffi.cast("uintptr_t", mhx.quarter))))
mhx.slow_chickens = idlemod.patches{
    {0x40EA04, "DC 0D 28 52 45 00", "DC 0D " .. address},
    {0x40EA1E, "DC 0D 28 52 45 00", "DC 0D " .. address},
}

local get_big_gun = idlemod.func(mhx.symbols.get_big_gun)
function mhx.get_big_gun()
    if mhx.in_round() and level[0] == 1 and edition[0] > 1 and has_big_gun[0] == 0 then get_big_gun() end
end

-- on_points(function(target, points) return other_points end): a hit gives points
local points = idlemod.event()
mhx.on_points = points.add
idlemod.hook(mhx.symbols.give_points, function(original, target, value, x, y)
    return original(target, points.fire(ffi.cast("mhx_object *", target), value), x, y)
end)

-- on_miss(function() end): a shot hit nothing but the landscape
local miss = idlemod.event()
mhx.on_miss = miss.add
idlemod.hook(mhx.symbols.check_shot, function(original)
    original()
    if big_gun[0] ~= 2 and clicked[0] ~= 0 and mhx.player.shells > 0 and target[0] == nil then miss.fire() end
end)

return mhx

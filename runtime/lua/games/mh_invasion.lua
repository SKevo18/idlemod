-- Moorhuhn Invasion.
-- The exe has no symbols, so all names here come from reading its code.

local ffi = require "ffi"
local bit = require "bit"

local invasion = {name = "Moorhuhn Invasion"}

invasion.symbols = {
    -- looks what the shot of this frame hits; runs once per frame of a round
    check_shot = {0x403F20, "void (__cdecl *)(void)", "8B 0D 18 B0 5B 00 83 EC 50"},
    -- target, points, distance of the number from the target; adds the points and shows them
    give_points = {0x413D80, "void (__cdecl *)(void *, int, int, int)", "A1 BC 46 5C 00 83 EC 2C"},
    -- points; adds them without a number at a target
    add_points = {0x412F30, "void (__cdecl *)(int)", "8B 15 08 75 5E 00 8B 42 14"},
}

ffi.cdef [[
#pragma pack(push, 1)
typedef struct {
    int16_t kind;         /* 1 is a flying chicken */
    int16_t state;        /* a chicken flies in 1 and 2 */
    uint32_t flags;       /* 0 in a free place of the list */
    int32_t x, y;         /* in the landscape, 65536 is a pixel */
    int32_t speed_x, speed_y;
    int16_t _18;
    int16_t layer;        /* of the landscape */
    uint8_t _1C[0x60 - 0x1C];
    void (__cdecl *on_hit)(void *);
    uint8_t _64[0x134 - 0x64];
} invasion_object;
typedef struct {
    uint8_t _0[8];
    int32_t x, y;         /* of the crosshair */
    int32_t _10;
    int32_t score;        /* the game ends if this changes without add_points */
    int32_t shown_score, shells;
    int32_t heavy_shells; /* 1 until the next reload; they hit everything around the crosshair */
    int32_t max_shells;
} invasion_player;
#pragma pack(pop)
]]

invasion.objects = ffi.cast("invasion_object *", 0x478C50)  -- 1000 of them
invasion.player = ffi.cast("invasion_player *", 0x5E7248)
invasion.time = ffi.cast("int32_t *", 0x5E7400)             -- 65536 is a second

local screen = ffi.cast("int32_t *", 0x5C4574)     -- 1 is a round, others are menus
local level = ffi.cast("int32_t *", 0x5BAFF0)      -- 1, 2, or 3 for the retro game; the landscape scrolls only in 1
local clicked = ffi.cast("int32_t *", 0x5C3E2C)
local target = ffi.cast("invasion_object **", 0x4C40F0)
local scroll = ffi.cast("int32_t *", 0x4CDE84)     -- two numbers for each layer, the first is its position
local secret_gun = ffi.cast("int32_t *", 0x5BB018) -- not 0 while it shoots by itself

function invasion.in_round() return screen[0] == 1 and level[0] ~= 3 end

invasion.add_points = idlemod.func(invasion.symbols.add_points)

-- The flying chicken on the screen that is closest to the crosshair, or nil.
function invasion.nearest_chicken()
    local nearest, distance = nil, math.huge
    for i = 0, 999 do
        local o = invasion.objects[i]
        if o.flags ~= 0 and o.kind == 1 and (o.state == 1 or o.state == 2) then
            local x, y = o.x / 65536 - (level[0] == 1 and scroll[o.layer * 2] or 0), o.y / 65536
            local d = (x - invasion.player.x) ^ 2 + (y - invasion.player.y) ^ 2
            if x > 0 and x < 800 and y > 0 and y < 600 and d < distance then nearest, distance = o, d end
        end
    end
    return nearest
end

-- slow_chickens(true) lets the chickens fly at a quarter of their speed. Their step is multiplied by a number that
-- other code uses too, so it gets its own.
invasion.quarter = ffi.new("double[1]", ffi.cast("double *", 0x461C90)[0] / 4)
local address = bit.tohex(bit.bswap(tonumber(ffi.cast("uintptr_t", invasion.quarter))))
invasion.slow_chickens = idlemod.patches{
    {0x4218BF, "DC 0D 90 1C 46 00", "DC 0D " .. address},
    {0x4218DE, "DC 0D 90 1C 46 00", "DC 0D " .. address},
}

-- on_points(function(target, points) return other_points end): a hit gives points
local points = idlemod.event()
local gave_points = false
invasion.on_points = points.add
idlemod.hook(invasion.symbols.give_points, function(original, target, value, x, y)
    gave_points = true
    original(target, points.fire(ffi.cast("invasion_object *", target), value), x, y)
end)

-- on_miss(function() end): a shot hit nothing but the landscape
local miss = idlemod.event()
invasion.on_miss = miss.add
idlemod.hook(invasion.symbols.check_shot, function(original)
    gave_points = false
    original()
    if clicked[0] == 0 or invasion.player.shells < 1 or secret_gun[0] ~= 0 then return end
    -- Heavy shells can hit several targets and do not set this one.
    local hit = target[0] ~= nil
    if invasion.player.heavy_shells == 1 then hit = gave_points end
    if not hit then miss.fire() end
end)

return invasion

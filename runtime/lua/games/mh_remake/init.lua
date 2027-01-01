-- Moorhuhn Remake.
-- The exe has no symbols, so all names here come from reading its code.

local ffi = require "ffi"
local bit = require "bit"

local remake = {name = "Moorhuhn Remake"}

remake.symbols = {
    -- looks what the shot of this frame hits; runs once per frame of a round
    check_shot = {0x404530, "void (__cdecl *)(void)", "53 56 C7 05 54 5E 49 00"},
    -- target, points, distance of the number from the target; adds the points and shows them
    give_points = {0x40C3E0, "void *(__cdecl *)(void *, int, int, int)", "A1 D4 40 55 00 83 EC 30"},
    -- points; adds them without a number at a target
    add_points = {0x40BD10, "void (__cdecl *)(int)", "8B 15 F8 45 57 00 8B 42 14"},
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
    uint8_t _1C[0x50 - 0x1C];
    void (__cdecl *on_hit)(void *);
    uint8_t _54[0xEC - 0x54];
} remake_object;
typedef struct {
    uint8_t _0[8];
    int32_t x, y;         /* of the crosshair */
    int32_t _10;
    int32_t score;        /* the game ends if this changes without add_points */
    int32_t shells, _1C, max_shells;
} remake_player;
#pragma pack(pop)
]]

remake.objects = ffi.cast("remake_object *", 0x45C2E0)  -- 1000 of them
remake.player = ffi.cast("remake_player *", 0x574348)
remake.time = ffi.cast("int32_t *", 0x5744F0)            -- 65536 is a second

local screen = ffi.cast("int32_t *", 0x553F9C)         -- 0 title, 1 round, 2 and 3 highscores, 4 boss screen
local clicked = ffi.cast("int32_t *", 0x553C3C)
local target = ffi.cast("remake_object **", 0x495E40)
local scroll = ffi.cast("int32_t *", 0x49E8D4)         -- two numbers for each layer, the first is its position

function remake.in_round() return screen[0] == 1 end

remake.add_points = idlemod.func(remake.symbols.add_points)

-- The flying chicken on the screen that is closest to the crosshair, or nil.
function remake.nearest_chicken()
    local nearest, distance = nil, math.huge
    for i = 0, 999 do
        local o = remake.objects[i]
        if o.flags ~= 0 and o.kind == 1 and (o.state == 1 or o.state == 2) then
            local x, y = o.x / 65536 - scroll[o.layer * 2], o.y / 65536
            local d = (x - remake.player.x) ^ 2 + (y - remake.player.y) ^ 2
            if x > 0 and x < 800 and y > 0 and y < 600 and d < distance then nearest, distance = o, d end
        end
    end
    return nearest
end

-- slow_chickens(true) lets the chickens fly at a quarter of their speed. Their step is multiplied by a number that
-- other code uses too, so it gets its own.
remake.quarter = ffi.new("double[1]", ffi.cast("double *", 0x448C80)[0] / 4)
local address = bit.tohex(bit.bswap(tonumber(ffi.cast("uintptr_t", remake.quarter))))
remake.slow_chickens = idlemod.patches{
    {0x40BF85, "DC 0D 80 8C 44 00", "DC 0D " .. address},
    {0x40BFA4, "DC 0D 80 8C 44 00", "DC 0D " .. address},
}

-- on_points(function(target, points) return other_points end): a hit gives points
local points = idlemod.event()
remake.on_points = points.add
idlemod.hook(remake.symbols.give_points, function(original, target, value, x, y)
    return original(target, points.fire(ffi.cast("remake_object *", target), value), x, y)
end)

-- on_miss(function() end): a shot hit nothing but the landscape
local miss = idlemod.event()
remake.on_miss = miss.add
idlemod.hook(remake.symbols.check_shot, function(original)
    original()
    if clicked[0] ~= 0 and remake.player.shells > 0 and target[0] == nil then miss.fire() end
end)

return remake

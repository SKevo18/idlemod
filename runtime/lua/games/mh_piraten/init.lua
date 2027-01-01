-- Moorhuhn Piraten.
-- The exe has no symbols, so all names here come from reading its code.

local ffi = require "ffi"
local bit = require "bit"

local piraten = {name = "Moorhuhn Piraten"}

piraten.symbols = {
    -- looks what the shot of this frame hits; runs once per frame of a round
    check_shot = {0x402810, "void (__cdecl *)(void)", "A1 F8 9B 4B 00 83 EC 50"},
    -- target, points, distance of the number from the target; adds the points and shows them
    give_points = {0x4058F0, "void (__cdecl *)(void *, int, int, int)", "A1 F0 9F 4B 00 8B 48 14"},
    -- the cannon comes up; the next click fires it
    get_cannon = {0x41C3F0, "void (__cdecl *)(void)", "B8 01 00 00 00 6A 29 A3 6C DF 63 00"},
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
    uint8_t _1C[0x64 - 0x1C];
    void (__cdecl *on_hit)(void *);
    uint8_t _68[0x138 - 0x68];
} piraten_object;
typedef struct {
    uint8_t _0[8];
    int32_t x, y;         /* of the crosshair */
    int32_t _10;
    int32_t score, shown_score, shells, _20, max_shells;
} piraten_player;
#pragma pack(pop)
]]

piraten.objects = ffi.cast("piraten_object *", 0x45F720)  -- 1000 of them
piraten.player = ffi.cast("piraten_player *", 0x4B9BD8)
piraten.time = ffi.cast("int32_t *", 0x4B9DE8)            -- 65536 is a second

-- Two switches that the game looks at but never sets.
piraten.infinite_ammo = ffi.cast("int32_t *", 0x4ABFF8)
piraten.freeze_time = ffi.cast("int32_t *", 0x4ABFFC)

local screen = ffi.cast("int32_t *", 0x544148)       -- 1 round, 5 its second level, others are menus
local level = ffi.cast("int32_t *", 0x4ABFF0)        -- the landscape scrolls only in 1
local clicked = ffi.cast("int32_t *", 0x543D34)
local target = ffi.cast("piraten_object **", 0x4ABB60)
local scroll = ffi.cast("int32_t *", 0x639ABC)       -- two numbers for each layer, the first is its position
local has_cannon = ffi.cast("int32_t *", 0x63DF6C)

function piraten.in_round() return screen[0] == 1 or screen[0] == 5 end

local function layer_position(layer)
    if level[0] ~= 1 then return 0 end
    return scroll[layer == 3 and 8 or layer * 2]
end

-- The flying chicken on the screen that is closest to the crosshair, or nil.
function piraten.nearest_chicken()
    local nearest, distance = nil, math.huge
    for i = 0, 999 do
        local o = piraten.objects[i]
        if o.flags ~= 0 and o.kind == 1 and (o.state == 1 or o.state == 2) then
            local x, y = o.x / 65536 - layer_position(o.layer), o.y / 65536
            local d = (x - piraten.player.x) ^ 2 + (y - piraten.player.y) ^ 2
            if x > 0 and x < 800 and y > 0 and y < 600 and d < distance then nearest, distance = o, d end
        end
    end
    return nearest
end

-- slow_chickens(true) lets the chickens fly at a quarter of their speed. Their step is multiplied by a number that
-- other code uses too, so it gets its own.
piraten.quarter = ffi.new("double[1]", ffi.cast("double *", 0x4491E0)[0] / 4)
local address = bit.tohex(bit.bswap(tonumber(ffi.cast("uintptr_t", piraten.quarter))))
piraten.slow_chickens = idlemod.patches{
    {0x419342, "DC 0D E0 91 44 00", "DC 0D " .. address},
    {0x419361, "DC 0D E0 91 44 00", "DC 0D " .. address},
}

local get_cannon = idlemod.func(piraten.symbols.get_cannon)
function piraten.get_cannon()
    if screen[0] == 1 and level[0] == 1 and has_cannon[0] == 0 then get_cannon() end
end

-- on_points(function(target, points) return other_points end): a hit gives points
local points = idlemod.event()
piraten.on_points = points.add
idlemod.hook(piraten.symbols.give_points, function(original, target, value, x, y)
    original(target, points.fire(ffi.cast("piraten_object *", target), value), x, y)
end)

-- on_miss(function() end): a shot hit nothing but the landscape
local miss = idlemod.event()
piraten.on_miss = miss.add
idlemod.hook(piraten.symbols.check_shot, function(original)
    original()
    if clicked[0] ~= 0 and piraten.player.shells > 0 and target[0] == nil then miss.fire() end
end)

return piraten

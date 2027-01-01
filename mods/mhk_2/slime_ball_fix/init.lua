-- Each slime ball needs a place in the physics of the game until it bursts after 20 seconds. The game gives a ball without
-- a place to the physics anyway, and crashes.
local ffi = require "ffi"
local mhk2 = restomod.game

ffi.cdef [[
#pragma pack(push, 1)
typedef struct {
    uint8_t _0[4];
    uint32_t words;
    uint8_t _8[0x44 - 8];
    uint32_t size;
    uint8_t _48[0x58 - 0x48];
    uint32_t *used;             /* a bit for each place */
} mhk2_places;
typedef struct { uint32_t type; uint8_t _4[0x48 - 4]; float age; } mhk2_ball;
typedef struct { uint8_t _0[0x48]; mhk2_ball **objects, **objects_end; } mhk2_world;
#pragma pack(pop)
]]

-- The numbers go into one byte with a sign, so 127 is the highest.
restomod.patch(0x468EA0, "6A 32", "6A 7F") -- things that can move at once
restomod.patch(0x468EA6, "6A 64", "6A 7F") -- all things, the game adds 4

local BALL = 0x59B2BC
local SPARE = 16 -- places that stay free for karts and other things

local function free_places()
    local places = restomod.follow("mhk2_places", 0x5E84FC, 4, 0, 0)
    if not places then return SPARE end
    local free = places.size
    for i = 0, places.words - 1 do
        local bits = places.used[i]
        while bits ~= 0 do
            bits = bit.band(bits, bits - 1)
            free = free - 1
        end
    end
    return free
end

local function burst_oldest()
    local world, oldest = mhk2.menu(), nil
    if not world then return end
    world = ffi.cast("mhk2_world *", world)
    for i = 0, tonumber(world.objects_end - world.objects) - 1 do
        local ball = world.objects[i]
        if ball ~= nil and ball.type == BALL and ball.age < 1e6 and (not oldest or ball.age > oldest.age) then
            oldest = ball
        end
    end
    if oldest then oldest.age = 1e9 end -- bursts with the next picture, like any ball that is too old
end

restomod.hook({0x457740, "void *(__cdecl *)(void)", "6A FF 68 2B B5 58 00"}, function(original)
    if free_places() < SPARE then burst_oldest() end
    return original()
end)

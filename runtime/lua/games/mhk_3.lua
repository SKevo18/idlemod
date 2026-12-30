-- Moorhuhn Kart 3.

local ffi = require "ffi"

local mhk3 = {name = "Moorhuhn Kart 3"}

mhk3.symbols = {
    -- kart, item
    set_item = {0x4F7020, "void (__thiscall *)(void *, int)", "8B 44 24 04 39 81 90 05 00 00 74 16"},
}

-- Two more are in the game's list, 8 (rocket) and 9 (oil), but nothing happens when a kart uses them.
mhk3.items = {
    none = 0, shield = 1, magnet = 2, shrinker = 3, froster = 4, turbo = 5, mine = 6, homing_rocket = 7, weight = 10,
    soap = 11, flash = 12,
}

ffi.cdef [[
#pragma pack(push, 1)
typedef struct { float max_speed, turbo_speed, acceleration; } mhk3_parameters;
typedef struct {
    uint8_t _0[0xC];
    mhk3_parameters *parameters;    // every kart has its own
    int32_t number;
    uint8_t _14[0x205 - 0x14];
    uint8_t can_drive;
    uint8_t _206[0x23C - 0x206];
    int32_t lap;                    // -1 before the start line, then from 0
    uint8_t _240[0x270 - 0x240];
    int32_t rank;                   // 0 is the first place
    uint8_t _274[0x471 - 0x274];
    uint8_t finished;
    uint8_t _472[0x590 - 0x472];
    int32_t item;
    uint8_t _594[0x283C - 0x594];
    float shield_time;              // seconds
} mhk3_kart;
typedef struct {
    uint8_t _0[0x28];
    int32_t mode;                   // 0 is a time trial, 2 a race without laps where the last kart drops out
    uint8_t _2C[0xC8 - 0x2C];
    int32_t laps;
} mhk3_settings;
typedef struct {
    uint8_t _0[4];
    mhk3_kart *karts[7];
    int32_t player;                 // index of the player's kart
    uint8_t _24[0x30 - 0x24];
    mhk3_settings *settings;
    uint8_t _34[0x3C - 0x34];
    uint8_t is_over;
    uint8_t _3D[0x50 - 0x3D];
    double time;                    // starts with the countdown
    uint8_t _58[0x70 - 0x58];
    int32_t kart_count;
} mhk3_race;
#pragma pack(pop)
]]

-- The race that is running. The game never clears its pointer, and the karts in it are only valid after loading.
local current = ffi.cast("mhk3_race **", 0x578040)
function mhk3.race()
    local race = current[0]
    if race ~= nil and race.is_over == 0 and race.time > 0 then return race end
end

function mhk3.player()
    local race = mhk3.race()
    if race then return race.karts[race.player] end
end

-- The karts of the other drivers.
function mhk3.rivals()
    local list, race = {}, mhk3.race()
    for i = 0, race and race.kart_count - 1 or -1 do
        if i ~= race.player then list[#list + 1] = race.karts[i] end
    end
    return list
end

-- set_item(kart, item): puts an item into the slot of a kart
mhk3.set_item = idlemod.func(mhk3.symbols.set_item)

return mhk3

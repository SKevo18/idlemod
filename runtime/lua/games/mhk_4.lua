-- Moorhuhn Kart Thunder.

local ffi = require "ffi"

local mhk4 = {name = "Moorhuhn Kart Thunder"}

mhk4.symbols = {
    -- profiles, driver, profile; the driver 0 is the player, and the profile -1 is the current one
    get_money = {0x4C11D0, "int (__thiscall *)(void *, int, int)", "8B 44 24 08 83 F8 FF 75 02 8B 01 8B 54 24 04"},
    -- profiles, driver, money, profile
    set_money = {0x4C1200, "void (__thiscall *)(void *, int, int, int)", "8B 44 24 0C 83 F8 FF 75 02 8B 01 8B 54 24 08"},
    -- The game calls these for every contact of a kart with a face of colreset.lwo or colmesh.lwo. They fill a joint
    -- for the physics and return it: joint settings, joint, contact
    touch_reset_zone = {0x4BEDE0, "void *(__thiscall *)(void *, void *, mhk4_contact *)",
                        "81 EC 90 00 00 00 56 57 8D 4C 24 08"},
    touch_wall = {0x4BE660, "void *(__thiscall *)(void *, void *, mhk4_contact *)",
                  "81 EC 28 01 00 00 53 55 56 8B E9 57"},
}

-- health, quad_damage and hammer are for the arena. The items from feather to electric_ray belong to one driver each,
-- and those of the frog, the turtle, the pumpkin and the alien crash the game with another driver.
mhk4.items = {
    none = -1, speed = 0, oil = 1, shield = 2, rocket = 3, fake_box = 4, freeze = 5, health = 6, quad_damage = 7,
    hammer = 8, feather = 9, bananas = 10, turbine = 11, turbine_2 = 12, turbine_1 = 13, turtle_shell = 14,
    pumpkin = 15, electric_ray = 16, mole_hole = 17,
}
mhk4.modes = {race = 0, coins = 1, time = 2, last_man_standing = 3}
-- What an object is for the physics. The scene file of a track gives each of its meshes one of these numbers.
mhk4.surfaces = {road = 10, snow = 11, grass = 12, sand = 13, wall = 20, reset_zone = 25}

ffi.cdef [[
#pragma pack(push, 1)
typedef struct {
    uint8_t _0[4];
    int32_t number;
    uint8_t _8[0x70 - 8];
    uint8_t reset;              // 1 puts the kart back onto the track
    uint8_t _71[0xA8 - 0x71];
    float x, y, z;
    uint8_t _B4[0x588 - 0xB4];
    float base_speed;           // what the computer's drivers start from when they choose their speed
    float speed, force;         // forwardSpeed and forwardForce of config.xml with the upgrades
    uint8_t _594[0x5CC - 0x594];
    int32_t special_item;       // the item that belongs to this driver
    int32_t lap;
    uint8_t _5D4[4];
    int32_t rank;               // 0 is the first place
    uint8_t _5DC[0x604 - 0x5DC];
    int32_t health;
    uint8_t _608[0x614 - 0x608];
    int32_t coins;
    int32_t item;
    uint8_t _61C[4];
    uint8_t finished;
    uint8_t _621[3];
    float finish_time;
    uint8_t _628[0x644 - 0x628];
    int32_t shield_ticks;       // 100 ticks are a second
    uint8_t _648[0x670 - 0x648];
    int32_t shell_ticks;        // protects like the shield, but without a sound
} mhk4_kart;
typedef struct {
    uint8_t _0[0x438];
    mhk4_kart *kart;            // for the parts of a kart
    uint8_t _43C[0x48C - 0x43C];
    int32_t surface;
} mhk4_object;
typedef struct { uint8_t _0[0x10]; mhk4_object *object; } mhk4_geom;
typedef struct { uint8_t _0[0x48]; mhk4_geom *a, *b; } mhk4_contact; // the two that touch
typedef struct { uint8_t _0[4]; int32_t mode; uint8_t _8[0x2C - 8]; int32_t laps; } mhk4_settings;
typedef struct {
    uint8_t _0[4];
    mhk4_settings *settings;
    uint8_t _8[0x18 - 8];
    int32_t player;             // index of the player's kart
    uint8_t _1C[0x4C8 - 0x1C];
    int32_t kart_count;
    mhk4_kart *karts[7];
} mhk4_race;
typedef struct {
    uint8_t _0[0x2C8];
    int32_t *profiles;          // the first number is the current profile
    uint8_t _2CC[0x38C - 0x2CC];
    int32_t state;              // 0 is the main menu, 1 is a race, the others are for loading
    uint8_t _390[4];
    mhk4_race *race;
} mhk4_program;
#pragma pack(pop)
]]

local program = ffi.cast("mhk4_program **", 0x554320)

-- The race that is running.
function mhk4.race()
    local p = program[0]
    if p ~= nil and p.state == 1 and p.race ~= nil then return p.race end
end

function mhk4.player()
    local race = mhk4.race()
    if race then return race.karts[race.player] end
end

-- The karts of the other drivers.
function mhk4.rivals()
    local list, race = {}, mhk4.race()
    for i = 0, race and race.kart_count - 1 or -1 do
        if i ~= race.player then list[#list + 1] = race.karts[i] end
    end
    return list
end

local get_money = idlemod.func(mhk4.symbols.get_money)
local set_money = idlemod.func(mhk4.symbols.set_money)

-- The player's money of the career, or nil if there is no profile. The shop shows a new amount when it opens again.
local function profiles()
    local p = program[0]
    if p ~= nil and p.profiles ~= nil and p.profiles[0] >= 0 then return p.profiles end
end

function mhk4.money()
    local list = profiles()
    if list then return get_money(list, 0, -1) end
end

function mhk4.set_money(amount)
    local list = profiles()
    if list then set_money(list, 0, amount, -1) end
end

return mhk4

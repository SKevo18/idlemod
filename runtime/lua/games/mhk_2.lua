-- Moorhuhn Kart 2 XXL, German V1.0 of March 2004.
-- Addresses and field offsets come from https://github.com/Markimk13/mhk2-experiments
-- (MIT License, Copyright (c) 2026 Markimk13).

local ffi = require "ffi"

local mhk2 = {name = "Moorhuhn Kart 2 XXL V1.0"}

mhk2.symbols = {
    -- car, item
    activate_powerup = {0x42D320, "void (__thiscall *)(void *, int)", "56 57 8B F1 E8 87 FB FF FF"},
    -- menu; starts the race that the game parameters describe
    start_race = {0x4122E0, "int (__thiscall *)(void *)", "6A FF 68 BF 6F 58 00"},
    -- vehicle, seconds; adds the forces of the engine, the wheels and the air for one step of the physics
    drive = {0x43F700, "void (__cdecl *)(mhk2_vehicle *, float)", "81 EC D0 00 00 00 53"},
    -- physics, pairs of bodies that are close, how many, room for the contacts, how many fit; returns the contacts found
    find_contacts = {0x4DC870, "unsigned (__cdecl *)(void *, void *, unsigned, mhk2_contact *, unsigned)",
                     "83 EC 54 8B 4C 24 60"},
    -- physics; writes down for each vehicle which meshes it touches
    note_contacts = {0x43F2D0, "void *(__cdecl *)(void *)", "83 EC 40 53 57 8B 7C 24 4C"},
    -- car; ends the siren, shield or turbo that is running
    end_powerup = {0x42CEB0, "void (__thiscall *)(void *)", "56 8B F1 8B 86 74 02 00 00"},
}

mhk2.items = {
    none = -1, rocket = 0, slime_ball = 1, siren = 2, shield = 3, black_hole = 4, fake_box = 5, x_field = 6, turbo = 7,
}
mhk2.item_names = {}
for name, id in pairs(mhk2.items) do mhk2.item_names[id] = name end

ffi.cdef [[
#pragma pack(push, 1)
typedef struct {
    uint8_t _0[0x268];
    float accel_factor, speed_factor;
    uint8_t _270[0x294 - 0x270];
    uint32_t touched[10];          /* addresses of the meshes that the vehicle touches */
    int32_t touched_count;
} mhk2_vehicle;
/* Two bodies that touch. A body of several meshes has the number of the mesh in part, any other 0xFFFF. */
typedef struct {
    uint8_t _0[0xB4];
    uint32_t body_a; uint16_t part_a; uint8_t _BA[2];
    uint32_t body_b; uint16_t part_b; uint8_t _C2[0xE0 - 0xC2];
} mhk2_contact;
typedef struct {
    uint8_t _0[0x88];
    uint32_t *borders, *borders_end;   /* meshes that set a kart back */
    uint8_t _90[8];
    uint32_t *gaps, *gaps_end;         /* meshes that let a kart fall */
} mhk2_track;
typedef struct {
    uint8_t _0[0x44];
    mhk2_vehicle *vehicle;
    uint8_t _48[0x258 - 0x48];
    float lap_times[3];
    int32_t laps;                  /* finished laps, the race ends at 3 */
    uint8_t _268[8];
    int32_t held_item;
    int32_t active_item;
    float active_item_time;
    uint8_t _27C[0x2D0 - 0x27C];
    int32_t state;
    uint8_t _2D4[0x304 - 0x2D4];
    int32_t number;
    uint8_t is_player;
} mhk2_car;
typedef struct { uint8_t _0[0x10]; mhk2_car **cars, **cars_end; uint8_t _18[8]; float race_time; } mhk2_car_manager;
typedef struct {
    uint8_t _0[0x10];
    int32_t engine_class;
    uint8_t _14[8];
    int32_t mode, track, championship, tracks[4];
    uint8_t _38[0xFD08 - 0x38];
    int32_t unlocked_class;
    uint32_t championship_2_classes;   /* a bit for each class whose second championship is open */
} mhk2_parameters;
typedef struct { uint8_t _0[0x24]; float box_respawn, rocket_speed, rocket_arm_delay, rocket_life_time; } mhk2_settings;
#pragma pack(pop)
]]

local function pointer(ctype, address)
    local slot = ffi.cast(ctype .. " **", address)
    return function()
        if slot[0] ~= nil then return slot[0] end
    end
end

mhk2.car_manager = pointer("mhk2_car_manager", 0x5E8520)
mhk2.parameters = pointer("mhk2_parameters", 0x5E84EC)
mhk2.settings = pointer("mhk2_settings", 0x5E8588)
mhk2.track = pointer("mhk2_track", 0x5E8500)

local program = pointer("void *", 0x5E851C)
function mhk2.menu()
    local p = program()
    if p and p[1] ~= nil then return p[1] end
end

-- The karts of the race that is running, the player's first.
function mhk2.cars()
    local list, manager = {}, mhk2.car_manager()
    if manager and manager.cars ~= nil then
        for i = 0, tonumber(manager.cars_end - manager.cars) - 1 do list[#list + 1] = manager.cars[i] end
    end
    return list
end

-- The karts that a person drives: one, or two with a split screen.
function mhk2.players()
    local list = {}
    for _, car in ipairs(mhk2.cars()) do
        if car.is_player ~= 0 then list[#list + 1] = car end
    end
    return list
end

mhk2.start_race = idlemod.func(mhk2.symbols.start_race)

-- on_powerup(function(car, item) return other_item end): a kart uses its item
-- mhk2.used_item is the item while the game starts its effect, and nil at any other time.
local powerup = idlemod.event()
mhk2.on_powerup = powerup.add
idlemod.hook(mhk2.symbols.activate_powerup, function(original, car, item)
    mhk2.used_item = powerup.fire(ffi.cast("mhk2_car *", car), item)
    original(car, mhk2.used_item)
    mhk2.used_item = nil
end)

return mhk2

-- Moorhuhn Kart 2 XXL, German V1.0 of March 2004.
-- Addresses and field offsets come from https://github.com/Markimk13/mhk2-experiments
-- (MIT License, Copyright (c) 2026 Markimk13).

local ffi = require "ffi"

local mhk2 = {name = "Moorhuhn Kart 2 XXL V1.0"}

mhk2.symbols = {
    -- the frame loop calls it once per frame, and nothing else does
    frame = {0x44AEC0, "void (__thiscall *)(void *)", "6A FF 68 98 A5 58 00"},
    -- car, item
    activate_powerup = {0x42D320, "void (__thiscall *)(void *, int)", "56 57 8B F1 E8 87 FB FF FF"},
    -- menu; starts the race that the game parameters describe
    start_race = {0x4122E0, "int (__thiscall *)(void *)", "6A FF 68 BF 6F 58 00"},
}

mhk2.items = {
    none = -1, rocket = 0, slime_ball = 1, siren = 2, shield = 3, black_hole = 4, fake_box = 5, x_field = 6, turbo = 7,
}
mhk2.item_names = {}
for name, id in pairs(mhk2.items) do mhk2.item_names[id] = name end

ffi.cdef [[
#pragma pack(push, 1)
typedef struct { uint8_t _0[0x268]; float accel_factor; float speed_factor; } mhk2_vehicle;
typedef struct {
    uint8_t _0[0x44];
    mhk2_vehicle *vehicle;
    uint8_t _48[0x270 - 0x48];
    int32_t held_item;
    int32_t active_item;
    float active_item_time;
    uint8_t _27C[0x2D0 - 0x27C];
    int32_t state;
    uint8_t _2D4[0x304 - 0x2D4];
    int32_t number;
} mhk2_car;
typedef struct { uint8_t _0[0x10]; mhk2_car **cars, **cars_end; uint8_t _18[8]; float race_time; } mhk2_car_manager;
typedef struct {
    uint8_t _0[0x10];
    int32_t engine_class;
    uint8_t _14[8];
    int32_t mode, track, championship, tracks[4];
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

mhk2.start_race = idlemod.func(mhk2.symbols.start_race)

-- on_frame(function() ... end)
local frame = idlemod.event()
mhk2.on_frame = frame.add
idlemod.hook(mhk2.symbols.frame, function(original, this)
    original(this)
    frame.fire()
end)

-- on_powerup(function(car, item) return other_item end): a kart uses its item
local powerup = idlemod.event()
mhk2.on_powerup = powerup.add
idlemod.hook(mhk2.symbols.activate_powerup, function(original, car, item)
    original(car, powerup.fire(ffi.cast("mhk2_car *", car), item))
end)

return mhk2

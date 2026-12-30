local ffi = require "ffi"
local mhk2, menu = idlemod.game, idlemod.menu

-- The game empties the slot after a use, so the item comes back with the next picture.
local used = {}
local infinite_items = menu.toggle("infinite_items", "Your items are never used up", function() used = {} end)
mhk2.on_powerup(function(car, item)
    if infinite_items.on and car.is_player ~= 0 then used[car.number] = item end
end)

local items = {}
for id = 0, 7 do items[#items + 1] = mhk2.item_names[id] end
menu.choice("item", "Give yourself an item", items, function(name)
    local cars = mhk2.players()
    if #cars == 0 then return menu.print("There is no race yet") end
    for _, car in ipairs(cars) do car.held_item = mhk2.items[name] end
end)

-- The game checks here if a kart has a siren or a shield or was just set back. The new code does the same, but it
-- first checks if a player drives the kart.
menu.toggle("invincible", "No item has an effect on you", idlemod.patches{
    {0x4310B1, "8B 86 48 02 00 00 83 F8 02 0F 84 FB 01 00 00 83 F8 03 0F 84 F2 01 00 00 83 BE 70 02 00 00 14 0F 84 E5 01 00 00",
               "8D 86 60 02 00 00 80 78 7C 00 75 0F 80 78 10 14 74 09 8A 40 E8 24 FE 3C 02 75 05 E9 EA 01 00 00 0F 1F 44 00 00"}, -- fake box
    {0x4312E3, "8B 86 48 02 00 00 83 F8 02 0F 84 F7 01 00 00 83 F8 03 0F 84 EE 01 00 00 83 BE 70 02 00 00 14 0F 84 E1 01 00 00",
               "8D 86 60 02 00 00 80 78 7C 00 75 0F 80 78 10 14 74 09 8A 40 E8 24 FE 3C 02 75 05 E9 E6 01 00 00 0F 1F 44 00 00"}, -- rocket
    {0x431507, "8B 86 48 02 00 00 83 F8 02 0F 84 84 01 00 00 83 F8 03 0F 84 7B 01 00 00 83 BE 70 02 00 00 14 0F 84 6E 01 00 00",
               "8D 86 60 02 00 00 80 78 7C 00 75 0F 80 78 10 14 74 09 8A 40 E8 24 FE 3C 02 75 05 E9 73 01 00 00 0F 1F 44 00 00"}, -- slime ball
    {0x4316BA, "8B 86 48 02 00 00 83 F8 02 0F 84 84 00 00 00 83 F8 03 74 7F 83 BE 70 02 00 00 14 74 76",
               "8D 86 60 02 00 00 80 78 7C 00 75 0F 80 78 10 14 74 09 8A 40 E8 24 FE 3C 02 75 02 EB 76"}, -- X field
    {0x43176E, "8B 86 48 02 00 00 83 F8 02 0F 84 2E 01 00 00 83 F8 03 0F 84 25 01 00 00 83 BE 70 02 00 00 14 0F 84 18 01 00 00",
               "8D 86 60 02 00 00 80 78 7C 00 75 0F 80 78 10 14 74 09 8A 40 E8 24 FE 3C 02 75 05 E9 1D 01 00 00 0F 1F 44 00 00"}, -- black hole
})

-- Material 3 of the track lets a kart fall, now only if no player drives it.
menu.toggle("no_fall", "You drive over gaps and do not fall", idlemod.patches{
    {0x431B78, "83 FF 03 0F 85 92 00 00 00 83 BE 9C 02 00 00 0F 0F 84 85 00 00 00 83 BE D0 02 00 00 02 75 7C",
               "8D 86 A0 02 00 00 83 FF 03 75 12 80 78 68 00 75 0C 80 78 30 02 75 06 80 78 FC 0F 75 02 EB 7C"},
})

menu.toggle("fast_respawn", "No waiting after the key for a respawn", idlemod.patches{
    {0x430C63, "C7 86 3C 02 00 00 00 00 00 3F", "66 0F 1F 84 00 00 00 00 00 90"},
})

local speed = menu.number("speed", "Speed and acceleration of your kart", {min = 0.5, max = 2.5, step = 0.25, value = 1})
local own = {}
idlemod.hook(mhk2.symbols.drive, function(original, vehicle, seconds)
    if speed.value == 1 or not own[tonumber(ffi.cast("uintptr_t", vehicle))] then return original(vehicle, seconds) end
    -- The turbo already accelerates by 5. With much more the kart turns over.
    local accel, top = vehicle.accel_factor, vehicle.speed_factor
    vehicle.accel_factor = math.min(accel * speed.value, math.max(accel, 5))
    vehicle.speed_factor = top * speed.value
    original(vehicle, seconds)
    vehicle.accel_factor, vehicle.speed_factor = accel, top
end)

menu.toggle("no_opponent_items", "Opponents never use their items", idlemod.patches{{0x43A5F4, "75 04", "EB 04"}})

menu.action("last_lap", "Go to the last lap of a championship race", function()
    local parameters, cars = mhk2.parameters(), mhk2.players()
    if #cars == 0 then return menu.print("There is no race yet") end
    -- The laps that were left out count 0 seconds, which would be a record in a time trial.
    if parameters.mode ~= 1 and parameters.mode ~= 3 then return menu.print("Only in a championship") end
    for _, car in ipairs(cars) do
        if car.state == 2 then car.laps = math.max(car.laps, 2) end
    end
end)

menu.action("unlock_all", "Open all classes and tracks for good", function()
    local parameters = mhk2.parameters()
    if not parameters then return menu.print("The game is still loading") end
    parameters.unlocked_class = math.max(parameters.unlocked_class, 2)
    parameters.championship_2_classes = bit.bor(parameters.championship_2_classes, 7)
end)

idlemod.on_frame(function()
    own = {}
    for _, car in ipairs(mhk2.players()) do
        own[tonumber(ffi.cast("uintptr_t", car.vehicle))] = true
        if used[car.number] and car.held_item == mhk2.items.none then car.held_item = used[car.number] end
        used[car.number] = nil
    end
end)

-- Moorhuhn Kart 3.

local ffi = require "ffi"
require "games.mhk_3.types"

local mhk3 = {name = "Moorhuhn Kart 3", symbols = require "games.mhk_3.symbols"}

-- Two more are in the game's list, 8 (rocket) and 9 (oil), but nothing happens when a kart uses them.
mhk3.items = {
    none = 0, shield = 1, magnet = 2, shrinker = 3, froster = 4, turbo = 5, mine = 6, homing_rocket = 7, weight = 10,
    soap = 11, flash = 12,
}

-- The last race that began to load. The game never clears this pointer.
mhk3.last_race = ffi.cast("mhk3_race **", 0x578040)

-- The race that is running. The karts in it are only valid after loading.
function mhk3.race()
    local race = mhk3.last_race[0]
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

-- Is this the index of a kart that somebody drives at this computer?
function mhk3.is_player(race, number)
    return number == race.player or race.player_count == 2 and number == race.second_player
end

-- A vector for the arguments of a function or for a field. The next call changes it.
local vector = ffi.new("mhk3_vector")
function mhk3.vector_of(x, y, z)
    vector.x, vector.y, vector.z = x, y, z
    return vector
end

-- Rockets that do not belong to the game but to a mod. They have the rocket fields of a kart.
mhk3.extra_rockets = {}

-- Functions that one mod calls and another one hooks. They are here because a function has other bytes after a hook.
-- symbols.lua describes what they do.
mhk3.set_item = restomod.func(mhk3.symbols.set_item)
mhk3.use_item = restomod.func(mhk3.symbols.use_item)
mhk3.mute_race = restomod.func(mhk3.symbols.mute_race)

return mhk3

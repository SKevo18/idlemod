-- Moorhuhn Kart Thunder.

local ffi = require "ffi"
require "games.mhk_4.types"

local mhk4 = {
    name = "Moorhuhn Kart Thunder",
    symbols = require "games.mhk_4.symbols",
    gui = require "games.mhk_4.ui.gui",
}

-- health, quad_damage and hammer are for the arena. The items from feather to electric_ray belong to one driver each,
-- and those of the frog, the turtle, the pumpkin and the alien crash the game with another driver.
mhk4.items = {
    none = -1, speed = 0, oil = 1, shield = 2, rocket = 3, fake_box = 4, freeze = 5, health = 6, quad_damage = 7,
    hammer = 8, feather = 9, bananas = 10, turbine = 11, turbine_2 = 12, turbine_1 = 13, turtle_shell = 14,
    pumpkin = 15, electric_ray = 16, mole_hole = 17,
}
-- What a race is for the program. In the LAN mode the pause menu does not stop the race.
mhk4.sessions = {single = 0, split_screen = 1, lan = 2, career = 3}
-- Who drives a kart. With none there is no kart, and remote is somebody in the LAN.
mhk4.drivers = {none = 0, player = 1, computer = 4, remote = 5}
mhk4.states = {menu = 0, race = 1, load_race = 2, delete_race = 3, load_menu = 5, delete_menu = 7}
mhk4.modes = {race = 0, coins = 1, time = 2, last_man_standing = 3}
-- What an object is for the physics. The scene file of a track gives each of its meshes one of these numbers.
mhk4.surfaces = {road = 10, snow = 11, grass = 12, sand = 13, wall = 20, reset_zone = 25}

local program = ffi.cast("mhk4_program **", 0x554320)

-- The Lua string of a mhk4_string
function mhk4.text(string)
    return ffi.string(string.capacity < 16 and string.text or string.pointer, string.size)
end

function mhk4.program()
    if program[0] ~= nil then return program[0] end
end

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

local get_money = restomod.func(mhk4.symbols.get_money)
local set_money = restomod.func(mhk4.symbols.set_money)

-- The player's money of the career, or nil if there is no profile. The shop shows a new amount when it opens again.
local function profiles()
    local p = program[0]
    if p ~= nil and p.profiles ~= nil and p.profiles[0] >= 0 then return p.profiles end
end

-- The name that the player typed for the profile, or nil without a profile.
function mhk4.profile_name()
    local list = profiles()
    if list then return mhk4.text(ffi.cast("mhk4_string *", ffi.cast("uint8_t *", list) + 0x74) + 7 * list[0]) end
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

-- Starts a race with the players of the lobby and ends it. Every player is kart 0 of the own game.
local values = require "lib.values"
local our = require "mod.session"
local menu = require "mod.menu"
local items = require "mod.race.items"
local mhk2 = restomod.game
local symbols = mhk2.symbols

-- The number of karts in a race with computer karts.
local kart_count = {}
for count = 1, 6 do
    kart_count[count] = restomod.patches{{0x409443, "BE 07 00 00 00", ("BE %02X 00 00 00"):format(count)}}
end

-- The game ends every race at the same lap, so a race with more or fewer laps starts with a different number.
local function start(race)
    menu.close()
    local session = {race = race, phase = "loading", laps = race.laps,
                     first_lap = mhk2.laps - race.laps, saved = mhk2.save_parameters(), puppets = {},
                     karts = {}, hits = items.hit_kinds()}
    our.session = session

    if #race.slots < 7 then kart_count[#race.slots](true) end
    local parameters = mhk2.parameters()
    parameters.mode, parameters.championship = mhk2.modes.championship, 2
    parameters.engine_class, parameters.track = race.class - 1, race.track - 1
    for i = 0, 3 do parameters.tracks[i] = race.track - 1 end
    mhk2.start_race(mhk2.menu())

    -- The game has drawn lots for the drivers and the grid.
    local number = 1
    for slot, info in ipairs(race.slots) do
        local kart = 0
        if slot ~= race.local_slot then kart, number = number, number + 1 end
        session.karts[slot] = kart
        parameters.drivers[kart], parameters.grid[slot - 1] = info.driver - 1, kart
    end
end

local function end_session()
    local session = our.session
    mhk2.restore_parameters(session.saved)
    if #session.race.slots < 7 then kart_count[#session.race.slots](false) end
    our.session = nil
end

-- The game puts the karts on the grid after the loading.
restomod.hook(symbols.reset_race, function(original, race)
    local session = our.session
    if not session then return original(race) end
    original(race)
    local cars = mhk2.cars()
    for slot, number in pairs(session.karts) do
        local car = cars[number + 1]
        car.laps = session.first_lap
        if number > 0 then session.puppets[values.address(car)] = {car = car, slot = slot} end
    end
    session.own = cars[1]
end)

restomod.hook(symbols.exit_race, function(original, race)
    if our.session then end_session() end
    return original(race)
end)

return start

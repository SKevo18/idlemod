-- Starts a time trial with the ghost of another player or without one, and puts everything back after it.
local ffi = require "ffi"
local ghosts = require "online.ghosts"
local hud = require "games.mhk_2.hud"
local menu = require "mod.menu"
local phantom_file = require "mod.phantom_file"
local mhk2 = restomod.game
local symbols = mhk2.symbols

local trial = {}

local session                  -- the time trial that this mod started, until the game is back in the menu

function trial.phase() return mhk2.in_menu() and not session and "menu" or "race" end

function trial.start(run, ghost)
    local parameters = mhk2.parameters()
    local header = ghost and phantom_file.write(run, ghost)

    menu.close()
    local entry = parameters.phantoms[run.class - 1] + (run.track - 1)
    session = {ghost = ghost, header = header, saved = mhk2.save_parameters(), entry = entry,
               player_entry = ffi.new("mhk2_phantom", entry[0]),
               player_phantom = ffi.new("mhk2_phantom", parameters.phantom)}
    phantom_file.use(ghost ~= nil)
    parameters.mode, parameters.engine_class, parameters.track = mhk2.modes.time_trial, run.class - 1, run.track - 1
    parameters.drivers[0] = run.driver - 1
    mhk2.start_race(mhk2.menu())
end

-- The driver of a phantom comes from the list in the parameters and not from its file. The game saves the parameters
-- before and after each race, so the entry of the player is only away in between.
restomod.hook(symbols.load_race, function(original, race)
    if session and session.header then session.entry[0] = session.header end
    return original(race)
end)

restomod.hook(symbols.exit_race, function(original, race)
    if session then
        mhk2.restore_parameters(session.saved)
        session.entry[0], mhk2.parameters().phantom = session.player_entry, session.player_phantom
        phantom_file.stop_using(session.ghost ~= nil)
        session = nil
    end
    return original(race)
end)

-- The kart of the ghost ----------------------------------------------------------------------------------------------

-- Without a phantom, its kart would stand on the grid.
restomod.hook(symbols.draw_car, function(original, car)
    if not (session and not session.ghost and car.is_phantom) then original(car) end
end)

hud.on_draw(function()
    local race = session and session.ghost and mhk2.race()
    if not race or race.phase < mhk2.phases.countdown or race.phase > mhk2.phases.finished then return end
    for _, car in ipairs(mhk2.cars()) do
        if car.is_phantom and car.position[1] > phantom_file.BELOW / 2 then
            local x, y, distance = hud.place_above(car)
            if x then hud.nametag(session.ghost.name, x, y, distance) end
        end
    end
end)

-- What happened to the run, until the pages with the results come.
hud.on_draw(function()
    local race, news = mhk2.race(), ghosts.news()
    if not race or not news or race.phase > mhk2.phases.finished then return end
    if mhk2.parameters().mode == mhk2.modes.time_trial then hud.write_news{news} end
end)

return trial

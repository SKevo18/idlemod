-- Time trials against the ghosts of others, see runtime/lua/online/ghosts. The game loads the phantom of the track that
-- comes with it. This gives it another driver and other frames, so the game plays it like its own ones. The game never
-- gets data that the format of the recordings did not check.

local bit = require "bit"
local ghosts = require "online.ghosts"
local elements = require "engines.kart.elements"
local menu = require "mod.menu"
local frames = require "mod.frames"
local time_trial = require "mod.time_trial"
local game = restomod.game
local call = game.functions

local STARTS_TRACK = 4          -- mhk_menu.orders

-- The screens of the menu where a time trial can start. The others show the result of the last one, or belong to the
-- start of the game.
local SCREENS = {["screen:mainmenu"] = true, ["screen:gamemode"] = true, ["screen:character"] = true,
                 ["screen:track"] = true, ["screen:ghosts"] = true}

local adapter = {
    id = "mhk_1",
    language = "de",
    drivers = game.drivers,
    tracks = game.track_names,
    classes = {"Normal"},
    laps = {time_trial.LAPS},
    default_class = 1,
    default_laps = time_trial.LAPS,
    format = frames.format,
    menu = menu.show,
}

function adapter.phase()
    local game_menu = game.menu()
    -- A track that starts again goes through the menu too, and the ghost has to stay then.
    if not game_menu or bit.band(game_menu.orders, STARTS_TRACK) ~= 0 or not SCREENS[elements.current(game_menu)] then
        return "busy"
    end
    time_trial.ghost = nil
    return "menu"
end

function adapter.start(run, ghost)
    local application, game_menu = game.application(), game.menu()
    time_trial.ghost = ghost
    menu.close()
    application.mode = 0
    call.set_variable(application, "Player1:Character", game.to_name(game.drivers[run.driver]))
    call.set_variable(application, "Track", game.to_name("Track:" .. run.track))
    game_menu.orders = bit.bor(game_menu.orders, STARTS_TRACK)
end

ghosts.run(adapter)

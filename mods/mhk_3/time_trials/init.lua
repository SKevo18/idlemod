-- Time trials against the ghosts of other players for Moorhuhn Kart 3. The game has time trials but no ghosts. The
-- ghost is a second kart that nobody drives and that follows a recording (runtime/lua/games/mhk_3/races/puppets.lua).
-- What counts karts does not see it, so the time trial goes on like one without a ghost and also counts for the high
-- scores of the game.

local ghosts = require "online.ghosts"
local races = require "games.mhk_3.races"
local show_page = require "mod.menu.leaderboard"
require "mod.race.display"
local ghost_kart = require "mod.race.ghost"
local record = require "mod.race.record"
local trial = require "mod.race.trial"

local KART_MODELS = 8

local adapter = {
    id = "mhk_3",
    language = "de",
    drivers = races.drivers,
    tracks = races.tracks,
    classes = {"50 ccm", "100 ccm", "150 ccm"},
    laps = {1, 2, 3, 4, 5},
    default_class = 1,
    default_laps = 3,
    format = record.format,
    menu = show_page,
}

function adapter.phase()
    if not races.menu() then return "busy" end
    trial.planned = nil
    return "menu"
end

function adapter.start(run, ghost)
    local model = races.menu().settings.trial_kart % KART_MODELS
    local karts = {[trial.PLAYER] = {driver = run.driver, kart = model, place = 0}}
    local plan = {}
    if ghost then
        plan = {name = ghost.name, puppet = {}}
        plan.states, plan.times, plan.grounds = ghost_kart.to_states(ghost.samples)
        karts[trial.GHOST] = {driver = ghost.driver, kart = (model + 1) % KART_MODELS, place = 1, puppet = plan.puppet}
    end
    races.start {mode = races.modes.time_trial, track = run.track, class = run.class, laps = run.laps, karts = karts,
                 can_restart = true}
    trial.planned = plan
end

ghosts.run(adapter)

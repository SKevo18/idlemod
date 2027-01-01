-- Time trials for Moorhuhn Kart Thunder, which has none itself. A time trial is a single race without computer karts,
-- upgrades and boxes with items. The ghost is a kart of the game's LAN mode that follows a recording
-- (runtime/lua/games/mhk_4/races).

local ghosts = require "online.ghosts"
local races = require "games.mhk_4.races"
local menu = require "mod.menu"
local our = require "mod.trial"
local ghost_kart = require "mod.race.ghost"
local hud = require "mod.race.hud"
local recorder = require "mod.race.recorder"
require "mod.race.rules"
local mhk4 = restomod.game

local PLAYER, GHOST = our.PLAYER, our.GHOST

local adapter = {
    id = "mhk_4",
    language = "de",
    drivers = races.drivers,
    tracks = races.tracks,
    classes = {"50 ccm", "100 ccm", "150 ccm"},
    laps = {3, 5, 8},
    default_class = 1,
    default_laps = 3,
    format = recorder.format,
    menu = menu.show,
}

function adapter.phase()
    if not races.is_menu() then return "busy" end
    our.trial = nil
    return "menu"
end

-- A new profile has the name of its driver until the player types another one.
local function suggest_name()
    local name = mhk4.profile_name()
    for _, driver in ipairs(races.drivers) do
        if name == driver then return end
    end
    if name then ghosts.suggest_name(name) end
end

function adapter.start(run, ghost)
    suggest_name()
    local new = {
        session = mhk4.sessions.single, track = run.track, class = run.class, laps = run.laps, ghost = ghost,
        karts = {[PLAYER] = {driver = run.driver, name = restomod.load("ghosts").name, is_player = true}},
        place = ghost_kart.place, before_update = recorder.before_update, after_update = recorder.after_update,
        on_delete = hud.delete, is_solid = false,
        is_ranked = function(slot) return slot == PLAYER end,
    }
    if ghost then
        new.karts[GHOST] = {driver = ghost.driver, name = ghost.name}
        new.states, new.times = ghost_kart.to_states(ghost.samples)
    end
    function new.is_gone() return new.clock > new.times[#new.times] end
    races.start(new)
    our.trial = new
    -- Otherwise the menu would start with the place of an older race.
    mhk4.program().settings.highscore = -1
end

ghosts.run(adapter)

-- Online races for Moorhuhn Kart Thunder, with the karts of the game's LAN mode (runtime/lua/games/mhk_4/races). The
-- network of the game is never connected, so positions, items and finish times come from the shared code instead of
-- its messages.

local mp = require "online.multiplayer"
local races = require "games.mhk_4.races"
local lan_karts = require "games.mhk_4.races.karts"
local menu = require "mod.menu"
local our = require "mod.session"
local items = require "mod.race.items"
local karts = require "mod.race.karts"
local lan_mode = require "mod.race.lan_mode"
local mhk4 = restomod.game

-- Until the first steps of the physics some values of a kart are not set.
local FIRST_PICTURES = 10

local adapter = {
    id = "mhk_4",
    kart_length = 2,
    language = "de",
    drivers = races.drivers,
    tracks = races.tracks,
    menu = menu.show,
    start = lan_mode.start,
    read = karts.read,
    receive = items.receive,
}

function adapter.phase()
    if races.is_menu() then
        our.session = nil
        return "menu"
    end
    if not our.session or our.session.is_over then return "busy" end
    if not mhk4.race() or our.session.picture < FIRST_PICTURES then return "loading" end
    if not our.session.released then return "ready" end
    return mhk4.player().finished ~= 0 and "finished" or "racing"
end

function adapter.go() our.session.released = true end

-- With the pause menu the player leaves before the shared code knows it.
function adapter.leave()
    if our.session then our.session.leaving = true end
end

function adapter.time() return mhk4.player().finish_time end

function adapter.nametag(_, slot) return lan_karts.nametag(mhk4.race().karts[slot - 1]) end

mp.run(adapter)

-- Online races for Moorhuhn Kart 3. The LAN game of Moorhuhn Kart 3 has no computer drivers in the karts of the others.
-- Each computer drives its own kart and shows the others where it is. This does the same with a normal race, in which
-- the karts of the others go where the shared code says (runtime/lua/games/mhk_3/races/puppets.lua).

local mp = require "online.multiplayer"
local driving = require "games.mhk_3.races.driving"
local races = require "games.mhk_3.races"
local hud = require "games.mhk_3.ui.hud"
local show_page = require "mod.menu.lobby"
local messages = require "mod.race.messages"
local state = require "mod.race.state"
local session = require "mod.session"
require "mod.race.loop"

-- A window that is minimized stops the game. In a room this would also stop the connection.
local stay_awake = restomod.patches {{0x4C3071, "C6 05 1C 6D 56 00 00", "0F 1F 80 00 00 00 00"}}

local adapter = {
    id = "mhk_3",
    drivers = races.drivers,
    tracks = races.tracks,
    language = "de",
    kart_length = driving.KART_LENGTH,
    read = state.read,
    receive = messages.receive,
}

function adapter.menu(view)
    stay_awake(view ~= nil and view.name ~= "home")
    show_page(view)
end

function adapter.phase()
    local now = session.current
    if now then
        local game = now.game
        if now.is_over or not game then return "loading" end
        if game.start_state == races.WAITING then return "ready" end
        return game.karts[0].finished ~= 0 and "finished" or "racing"
    end
    return races.menu() and "menu" or "busy"
end

function adapter.start(race)
    local now = {race = race, puppets = {}}
    session.current = now
    local karts = {}
    for slot, info in ipairs(race.slots) do
        local number = session.number_of(slot)
        if not info.is_local then now.puppets[number] = {slot = slot, info = info, last_use = 0} end
        karts[number] = {driver = (info.driver - 1) % #races.drivers + 1, kart = slot - 1, place = slot - 1,
                         name = info.name, puppet = now.puppets[number]}
    end
    now.run = {
        mode = races.modes.one_race, track = race.track, class = race.class, laps = race.laps, karts = karts,
        on_load = function(game) now.game = game end,
    }
    stay_awake(true)
    races.start(now.run)
end

function adapter.go() session.current.is_released = true end

function adapter.leave()
    local now = session.current
    if not now then return end
    now.is_over = true
    races.leave(now.run)
end

function adapter.time() return session.current.game.karts[0].driven_time end

function adapter.nametag(race, slot)
    if session.current.game then return hud.nametag(session.kart_of(slot).position) end
end

mp.run(adapter)

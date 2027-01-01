-- Online races. This is the adapter between runtime/lua/online/multiplayer and the game.

local bit = require "bit"
local session = require "mod.session"
local clamp = require("lib.values").clamp
local lobby = require "mod.menu.lobby"
local state = require "mod.race.state"
local items = require "mod.race.items"
local puppets = require "mod.race.puppets"
require "mod.race.grid"
require "mod.race.track"
local game = restomod.game
local call = game.functions

local STARTS_TRACK = 4          -- mhk_menu.orders
local DRIVERS, TRACKS = game.drivers, #game.track_names

local before_race               -- settings of the game that a race changes

local function set_variable(name, value) call.set_variable(game.application(), name, game.to_name(value)) end

local adapter = {
    id = "mhk_1",
    language = "de",
    drivers = DRIVERS,
    tracks = game.track_names,
    kart_length = puppets.KART_LENGTH,
    menu = lobby.show,
    read = state.read,
    receive = items.receive,
    nametag = puppets.nametag,
}

function adapter.start(race)
    session.begin(race)
    state.reset()

    lobby.close()
    local application, game_menu = game.application(), game.menu()
    before_race = {mode = application.mode}
    for _, name in ipairs {"Track", "Player1:Character"} do
        before_race[name] = game.text(call.get_variable(application, name))
    end
    application.mode = 2
    set_variable("Player1:Character", DRIVERS[race.slots[race.local_slot].driver] or DRIVERS[1])
    set_variable("Track", ("Track:%d"):format(clamp(race.track, 1, TRACKS)))
    game_menu.orders = bit.bor(game_menu.orders, STARTS_TRACK)
end

-- Runs in the menu, after the end of the race.
local function forget_race()
    game.application().mode = before_race.mode
    for _, name in ipairs {"Track", "Player1:Character"} do
        -- Before the first choice in the menu there is nothing to put back.
        if before_race[name] ~= "" then set_variable(name, before_race[name]) end
    end
    session.race, session.puppets, before_race = nil, nil, nil
end

function adapter.go() session.going = true end

function adapter.phase()
    if not session.race then return game.menu() and "menu" or "busy" end
    local track = game.track()
    if not track then
        if (session.track_seen or session.leaving) and game.menu() then
            forget_race()
            return "menu"
        end
        return session.leaving and "busy" or "loading"
    end
    session.track_seen = true
    if session.leaving then return "busy" end
    if track.state == 1 or track.state == 2 then return "loading" end
    if session.finish_time then return "finished" end
    return session.going and "racing" or "ready"
end

function adapter.leave()
    if not session.race then return end
    session.leaving = true
    local game_menu = game.menu()
    if game_menu and not session.track_seen then
        game_menu.orders = bit.band(game_menu.orders, bit.bnot(STARTS_TRACK))
    end
end

function adapter.time() return session.finish_time or 0 end

require("online.multiplayer").run(adapter)

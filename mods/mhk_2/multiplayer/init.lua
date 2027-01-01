-- Online races for Moorhuhn Kart 2. This file tells the shared code in runtime/lua/online/multiplayer how to start a
-- race in this game, and what to do with the karts.
local mp = require "online.multiplayer"
local our = require "mod.session"
local menu = require "mod.menu"
local nametag = require "mod.race.hud"
local states = require "mod.race.states"
require "mod.race.puppets"
local items = require "mod.race.items"
local start = require "mod.race.start"
require "mod.race.flow"
local mhk2 = restomod.game

local adapter = {
    id = "mhk_2",
    drivers = mhk2.drivers,
    tracks = mhk2.tracks,
    kart_length = 1.9,
    language = "de",
    start = start,
    read = states.read,
    receive = items.receive,
    nametag = nametag,
}

-- The game stands still while another window has the focus. With other players it has to go on.
local run_in_background = restomod.patches{
    {0x4728F2, "C6 05 94 4F 5C 00 00", "C6 05 94 4F 5C 00 01"},
    {0x47296A, "C6 05 DE B0 87 00 00", "C6 05 DE B0 87 00 01"},
}

function adapter.phase()
    if our.session then return our.session.phase end
    return mhk2.in_menu() and "menu" or "busy"
end

function adapter.go() our.session.going = true end

function adapter.leave()
    if our.session then our.session.leaving = true end
end

function adapter.time() return our.session.time end

function adapter.menu(view)
    run_in_background(view ~= nil or our.session ~= nil)
    menu.show(view)
end

mp.run(adapter)

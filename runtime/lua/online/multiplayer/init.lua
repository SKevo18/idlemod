-- Online races for the Moorhuhn Kart games: lobbies, votes for the next track, and the karts of the others. It works
-- with every game that has an adapter, which is a table with these fields:
--
--   id            ID of the game, also on the server (internal/multiplayer/games)
--   drivers       names of the drivers
--   kart_length   about the length of a kart in units of the game
--   phase()       "busy", "menu", "loading", "ready", "racing" or "finished", see below
--   start(race)   loads the track. Works while the phase is "menu". race.laps is the number of laps, while race.track,
--                 race.class and the driver of a slot are positions in the lists of the server for this game.
--   go(race)      starts the countdown that the game holds while the phase is "ready"
--   read(race, state)      fills an mp_state (online/motion.lua) from the own kart
--   receive(race, slot, kind, values)      an event that race:send(kind, values) of another player sent. The adapter
--                 checks the values, because they can be anything.
--   time(race)    seconds that the own kart needed, once the phase is "finished"
--   leave(race)   ends the race in any phase and goes back to a menu
--   frame(race)   can be left out, runs once for each picture
--   nametag(race, slot) -> x, y, distance of the name of a kart in pixels, or nil if it is behind the camera
--   language      "de" or "en"
--   tracks        names of the tracks in the language of the game, can be left out
--   menu(view)    shows a screen with the game's own menus, once for each picture outside of races. The view is nil while
--                 the multiplayer menu is closed. During a race it only runs with the view "leave", and then once with nil.
--
-- The game has a button "Multiplayer" that calls mp.open(), and its Escape and its button for going back call mp.back().
-- A view has these fields:
--
--   name          "home", "room", "vote", or "leave" for the question in a race
--   key           a text that changes with everything else in the view
--   title, subtitle, message (an error), back (label of the button for going back)      subtitle and message can be nil
--   rows          a list of {id, label, value, is_marked, track, driver} with the functions for what the row can do:
--                 press() for a button, change(by) for a choice with left and right, and for a text input type(letter),
--                 erase() and set(whole text). A row without a function only informs.
--   players       a list of {name, detail, driver, is_own}, for "room" and "vote"
--   results       a list of {name, time} of the last race, for "room" and "vote"
--
-- mp.hud() says what to draw over a race, with the fonts of the game: nametags as {text, x, y, distance, slot}, messages
-- as texts, and after the own finish standings as {place, name, detail, is_own}. It is nil without a race.
--
-- The own kart is only driven here, and the karts of the others only follow race:state(slot). The phase is "ready" when
-- all karts are on the grid, "racing" from the countdown on, and "finished" when the own kart is through the finish.

local client_class = require "online.multiplayer.client"
local race_class = require "online.multiplayer.race"
local make_screens = require "online.multiplayer.screens"
local all_texts = require "online.multiplayer.texts"
local default_name = require "online.default_name"
local unfair = require "online.unfair"
require "online.motion" -- for the type mp_state
local ffi = require "ffi"

local DEFAULT_SERVER = "play-og.moorhuhn.online:24570"
local SEND_RATE = 1 / 20 -- seconds
local START_TIMEOUT = 15 -- seconds that a game can stay in its menu after start()

local mp = {}

local adapter, client, saved, texts, screens
local is_open, shows_leave = false, false
local session = {error = nil, lobby = nil, race = nil, notices = {}}
local state_size = ffi.sizeof("mp_state")

-- lobby and race are nil if there is none, and error is a text or nil.
mp.session = session

local function notice(format, ...)
    table.insert(session.notices, {text = format:format(...), ends = restomod.time() + 5})
end

local function save() restomod.save("multiplayer", saved) end

function mp.name() return saved.name end
function mp.driver() return saved.drivers[adapter.id] or 1 end

local function send_profile()
    if client then client:say {t = "profile", name = saved.name, driver = mp.driver()} end
end

function mp.set_name(name)
    saved.name = name
    save()
    send_profile()
end

function mp.set_driver(driver)
    saved.drivers[adapter.id] = (driver - 1) % #adapter.drivers + 1
    save()
    send_profile()
end

-- Calls a function of the adapter. An error ends the race and leaves the game and the lobby alone.
local function call(name, ...)
    local arguments, count = {...}, select("#", ...)
    local results = {xpcall(function() return adapter[name](unpack(arguments, 1, count)) end, debug.traceback)}
    if results[1] then return unpack(results, 2, 4) end
    restomod.log("error in %s of the multiplayer mod: %s", name, results[2])
    session.error = texts.broken
    if name ~= "leave" then mp.quit_race() end
end

local function end_race()
    local race = session.race
    session.race, session.notices, shows_leave = nil, {}, false
    if race and race.started then call("leave", race) end
end

-- Leaves the race but not the lobby.
function mp.quit_race()
    if not session.race then return end
    client:say {t = "quit", race = session.race.number}
    end_race()
end

local handlers = {}

function handlers.error(message) session.error = texts.errors[message.code] or message.code end

function handlers.left() session.lobby = nil end

function handlers.lobby(message)
    -- An error of the last race stays until the next one begins to load.
    if not session.lobby or message.phase == "loading" then session.error = nil end
    session.lobby = message
end

function handlers.race(message)
    end_race()
    local race = race_class.new(client, message, adapter)
    if race.local_slot then session.race, race.received = race, restomod.time() end
end

function handlers.go(message, race) race.go_at = message.at end

local ON_TRACK = {ready = true, racing = true, finished = true}

function handlers.event(message, race)
    local slot = race.slots[message.slot]
    if not race.is_loaded or not slot or slot.is_local or type(message.values) ~= "table" then return end
    if ON_TRACK[call("phase")] then -- the game may have unloaded the track since the last picture
        call("receive", race, message.slot, message.kind, message.values)
    end
end

function handlers.finished(message, race)
    local slot = race.slots[message.slot]
    slot.time = message.time
    race.finishers = (race.finishers or 0) + 1
    if not slot.is_local then notice(texts.finished, slot.name, race.finishers) end
end

function handlers.gone(message, race)
    local slot = race.slots[message.slot]
    slot.left = true
    if slot.is_local then
        session.error = texts.too_slow
        end_race()
    else
        notice(texts.left, slot.name)
    end
end

handlers["end"] = end_race

local function on_message(message)
    local handler = handlers[message.t]
    if message.t == "welcome" and client.after_welcome then
        client:say(client.after_welcome)
    elseif handler and message.race and message.t ~= "race" then
        if session.race and session.race.number == message.race then handler(message, session.race) end
    elseif handler then
        handler(message)
    end
end

local function on_state(number, slot, time, body)
    if session.race and session.race.number == number then session.race:on_state(slot, time, body) end
end

function mp.server() return os.getenv("RESTOMOD_SERVER") or saved.server or DEFAULT_SERVER end

-- Sends a message, after connecting if that is necessary.
local function ask(message)
    session.error = nil
    if client and client.status == "open" then return client:say(message) end
    if client then client:close() end
    local host, port = mp.server():match("^%[?(.-)%]?:(%d+)$")
    if not host then
        session.error = texts.bad_server
        return
    end
    client = client_class.new({game = adapter.id, name = saved.name, driver = mp.driver()}, on_message, on_state)
    client.after_welcome = message
    client:connect(host, tonumber(port))
end

-- The public lobbies are only for players with the rules of the game.
function mp.quick_play()
    session.error = unfair(restomod.menu.has_effect(restomod.time()), texts)
    if not session.error then ask {t = "quick"} end
end
function mp.create_room() ask {t = "create"} end
function mp.join_room(code) ask {t = "join", code = code} end
function mp.vote(track) client:say {t = "vote", track = track} end
function mp.start_race() client:say {t = "start"} end
function mp.configure(settings)
    client:say {t = "settings", pick = settings.pick, laps = settings.laps, class = settings.class}
end

-- Leaves the lobby and the server.
function mp.leave()
    if session.race then mp.quit_race() end
    if client then client:close() end
    client, session.lobby = nil, nil
end

-- "offline", "connecting" or "open", then the ping in milliseconds and whether UDP works
function mp.connection()
    if not client or client.status == "closed" then return "offline" end
    return client.status, client:ping(), client:has_udp()
end

-- The button in the menu of the game. In a race this asks whether to leave it.
function mp.open()
    is_open = true
    shows_leave = session.race ~= nil and session.race.started or false
end

function mp.back()
    if session.race and session.race.started then
        shows_leave = false
        return
    end
    is_open, session.error = session.lobby ~= nil, nil -- from a lobby back to the first screen
    mp.leave()
end

function mp.hud()
    local race = session.race
    if race and race.is_loaded then return screens.hud(race) end
end

function mp.is_owner() return session.lobby ~= nil and session.lobby.owner == client.id end
function mp.own_id() return client and client.id end

-- Seconds until the phase of the lobby ends, or nil.
function mp.remaining()
    local now = client and client:now()
    if session.lobby and session.lobby.ends > 0 and now then return math.max(0, (session.lobby.ends - now) / 1000) end
end

-- The lists of the server for this game: name, tracks, laps, classes, drivers.
function mp.game() return client and client.game end

local function update_race()
    local race, now = session.race, restomod.time()
    local phase = call("phase")
    if session.race ~= race then return end
    if not race.started then
        if phase == "menu" then
            race.started, race.start_time = true, now
            call("start", race)
        end
        return
    end
    if phase == "menu" then
        -- The player left with the menu of the game, or the game did not start the race.
        if race.is_loading or now - race.start_time > START_TIMEOUT then mp.quit_race() end
        return
    end
    race.is_loading = true
    race.phase = phase
    if phase == "loading" or phase == "busy" then return end

    race.is_loaded = true
    if not race.said_ready then
        race.said_ready = true
        client:say {t = "ready", race = race.number}
    end
    if phase == "ready" and race.go_at and client:now() and client:now() >= race.go_at then call("go", race) end
    if session.race == race and now >= (race.next_send or 0) then
        race.next_send = now + SEND_RATE
        local state = ffi.new("mp_state")
        call("read", race, state)
        race.own_progress = state.progress
        client:send_state(race.number, ffi.string(state, state_size))
    end
    if session.race == race and phase == "finished" and not race.said_finish then
        race.said_finish = true
        client:say {t = "finish", race = race.number, time = call("time", race)}
    end
    if session.race == race and adapter.frame then call("frame", race) end
end

local leave_was_shown = false
local function show_menu()
    if session.race and session.race.started then
        if shows_leave or leave_was_shown then call("menu", shows_leave and screens.view(true) or nil) end
        leave_was_shown = shows_leave
    elseif call("phase") == "menu" then
        leave_was_shown = false
        call("menu", (is_open or session.lobby) and screens.view(false) or nil)
    end
end

local function on_frame()
    if client then
        client:poll()
        if client.status == "closed" then
            local problem = client.problem and texts.lost
            restomod.log("connection lost: %s", client.problem)
            client, session.lobby = nil, nil
            end_race()
            session.error = problem
            is_open = true
        end
    end
    if session.race then update_race() end
    while session.notices[1] and session.notices[1].ends < restomod.time() do table.remove(session.notices, 1) end
    show_menu()
end

-- Starts the mod of a game.
function mp.run(game_adapter)
    adapter = game_adapter
    saved = restomod.load("multiplayer")
    saved.drivers = type(saved.drivers) == "table" and saved.drivers or {}
    if type(saved.name) ~= "string" or saved.name == "" then
        saved.name = default_name()
    end
    restomod.menu.text("server", "Server for online races, as host:port", mp.server(), function(value)
        if not value:find("^.+:%d+$") then error("the server has to look like example.com:24570", 0) end
        saved.server = value
        save()
    end)
    texts = all_texts[adapter.language]
    screens = make_screens(mp, adapter, texts)
    restomod.on_frame(on_frame)
end

return mp

-- The course of a race. The countdown waits for all players, the race goes on behind the pause menu, and after the
-- finish the result pages of the game do not come.
local ffi = require "ffi"
local values = require "lib.values"
local our = require "mod.session"
local mhk2 = restomod.game
local symbols, phases = mhk2.symbols, mhk2.phases

local COUNTDOWN = 3.999        -- where the game starts to count
local FINISHED = 3             -- car.state

-- The menu page that opens when the window loses the focus.
restomod.hook(symbols.race_event, function(original, ...)
    if not our.session then original(...) end
end)

restomod.hook(symbols.estimate_times, function(original, manager)
    if not our.session then original(manager) end
end)

-- The computer drives the own kart after the finish, and then the game reads the second kart, also if there is none.
restomod.hook(symbols.lead, function(original, manager, car)
    local session = our.session
    if session and #session.race.slots == 1 then return 0 end
    return original(manager, car)
end)

-- "Repeat the race" is not on the first page for a pause.
local PAUSE, PAUSE_WITH_REPEAT = 10, 11
restomod.hook(symbols.set_page, function(original, menu, page)
    original(menu, our.session and page == PAUSE_WITH_REPEAT and PAUSE or page)
end)

local press_start, no_input = false, false
restomod.hook(symbols.read_input, function(original, input, action)
    if no_input then return 0 end
    if press_start and ffi.string(action) == "menu select" then return 1 end
    return original(input, action)
end)

local LAP_TEXT = 100 -- "Lap %d/3"
restomod.hook(symbols.get_text, function(original, texts, result, number, line)
    original(texts, result, number, line)
    local session = our.session
    if session and number == LAP_TEXT then
        local text = result.capacity == 15 and result.text or result.address
        for i = 0, result.length - 1 do
            if text[i] == 0x33 then text[i] = 0x30 + session.laps end
        end
    end
    return result
end)

local function before_update(race)
    local session = our.session
    if session.leaving and race.phase ~= phases.leave then
        race.phase, race.fade, race.brightness, race.paused = phases.leave, -1, 1, false
    end
    -- The flight over the track ends with a key.
    press_start = race.phase == phases.flight
    if race.phase == phases.countdown then
        if not session.going then race.countdown = COUNTDOWN end
        session.own.lap_time = 0 -- the clock of the first lap already runs on the start line
    end
end

local function after_update(race)
    local session = our.session
    local own, hud = session.own, mhk2.hud()
    if own.state >= FINISHED and not session.time then session.time = mhk2.car_manager().race_time end
    if race.phase == phases.finished then race.phase = phases.race end -- else the result pages come
    if session.time then own.held_item = mhk2.items.none end

    if session.time then
        session.phase = "finished"
    elseif session.going then
        session.phase = "racing"
    elseif race.phase == phases.countdown then
        session.phase = "ready"
    end
    hud.time[0] = mhk2.car_manager().race_time
    hud.lap[0] = values.clamp(own.laps - session.first_lap, 0, session.laps - 1)
end

restomod.hook(symbols.update_race, function(original, race, seconds)
    local session = our.session
    if not session or not session.own then return original(race, seconds) end
    before_update(race)
    local result = original(race, seconds)
    press_start = false
    if race.paused then
        -- The game has only cared for the menu. The others drive on, so the race does too.
        race.paused, no_input = false, true
        original(race, seconds)
        race.paused, no_input = true, false
    end
    after_update(race)
    return result
end)

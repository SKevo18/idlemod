-- The track of the game during an online race. It waits for the others at the start and stays after the finish.

local session = require "mod.session"
local lobby = require "mod.menu.lobby"
local hud = require "mod.race.hud"
local state = require "mod.race.state"
local game = restomod.game
local call = game.functions

local QUIT = "menu:" .. lobby.SCREEN
local COUNTDOWN = 4

restomod.hook(game.symbols.functions.update_track, function(original, track)
    if not session.race then return original(track) end
    local application = game.application()
    if session.leaving and track.state ~= 7 then
        call.command(track, game.to_name(QUIT))
    elseif track.state == 3 and not session.released then
        if not session.track_prepared then
            session.track_prepared = true
            hud.prepare(track, track.laps)
        end
        session.released = session.going
        track.start_time = application.time + COUNTDOWN + (session.going and 0 or 0.9)
    end
    original(track)
    if game.track() ~= track then return end -- it is over and deleted
    if track.state == 5 then
        -- The menu is open, but the race goes on.
        call.touch_pickups(track)
        call.touch_karts(track)
        call.touch_karts(track)
    end
    state.measure_velocity()
    hud.draw(track)
end)

restomod.hook(game.symbols.functions.set_track_state, function(original, track, new_state)
    if session.race and new_state == 8 then
        -- The game would show the finish for 3 seconds and then its results. The track stays in the race instead.
        local application = game.application()
        session.finish_time = session.finish_time or application.time - track.race_time
        return
    end
    original(track, new_state)
end)

restomod.hook(game.symbols.functions.pause, function(original, application, stop)
    if not session.race then original(application, stop) end
end)

for _, name in ipairs {"save_classic_results", "save_extra_results"} do
    restomod.hook(game.symbols.functions[name], function(original, track)
        if not session.race then original(track) end
    end)
end

-- The menu of the track asks whether to restart, and "no" goes to the main menu. In a race it asks whether to leave, so
-- "yes" goes to the screen of the lobby, and "no" closes the question.
restomod.hook(game.symbols.functions.command, function(original, track, command)
    local text = session.race and game.text(command) or ""
    if text == "menu:start:main" then command = game.to_name("closepopup")
    elseif text:find("^menu:") then command = game.to_name(QUIT) end
    original(track, command)
end)

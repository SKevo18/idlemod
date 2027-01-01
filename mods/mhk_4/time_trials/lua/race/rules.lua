-- What makes a time trial out of a single race. There are no boxes with items, only the player has to finish, and the
-- race is no highscore.

local ghosts = require "online.ghosts"
local ghost = require "mod.race.ghost"
local our = require "mod.trial"
local mhk4 = restomod.game
local symbols = mhk4.symbols

local GHOST = our.GHOST

local show_boxes = restomod.func(symbols.show_boxes)

-- The game counts down the timer of a box and shows the box at 0.
local function remove_boxes(game_race)
    show_boxes(game_race, 0)
    for _, name in ipairs {"boxes", "special_boxes"} do
        local first = game_race[name]
        for i = 0, game_race[name .. "_end"] - first - 1 do first[i].timer = -1 end
    end
end

restomod.hook(symbols.start_race, function(original, game_race)
    original(game_race)
    -- It also runs while the track loads, before the program says that there is a race.
    local trial = our.trial
    if not trial or trial.is_over then return end
    trial.clock, trial.samples, trial.lap_times, trial.lap_start = 0, {}, {}, 0
    trial.is_done, trial.next = false, 2
    ghosts.started()
    remove_boxes(game_race)
    if trial.ghost then ghost.hide_parts(game_race) end
end)

-- The race is over when the player is through the finish. The game notices this a picture late, but it also has the
-- exact time, which is the sum of the laps.
restomod.hook(symbols.check_finish, function(original, kart, time, laps)
    if not our.race() then return original(kart, time, laps) end
    if kart.number == GHOST - 1 then return 1 end
    local was_finished = kart.finished ~= 0
    local result = original(kart, time, laps)
    if not was_finished and kart.finished ~= 0 then kart.finish_time = kart.lap_start end
    return result
end)

-- The results of the game show the ghost with its time.
restomod.hook(symbols.show_results, function(original, game_race)
    if our.race() and our.trial.ghost then
        local kart = game_race.karts[GHOST - 1]
        kart.finished, kart.finish_time = 1, our.trial.ghost.time / 1000
    end
    return original(game_race)
end)

-- A race without upgrades and items is no highscore of the game. It writes none for a race on a split screen.
restomod.hook(symbols.record_results, function(original, game_race)
    if not our.race() then return original(game_race) end
    game_race.settings.session = mhk4.sessions.split_screen
    original(game_race)
    game_race.settings.session = our.trial.session
end)

-- Tells the shared code when a time trial starts, and gives it each one that the player finishes, with the drive that
-- the game has recorded.
local ffi = require "ffi"
local ghosts = require "online.ghosts"
local mhk2 = restomod.game
local symbols = mhk2.symbols

local FRAME = ffi.sizeof("mhk2_phantom_frame")

local finish = {}

local recorder = restomod.func(symbols.recorder)

-- The samples of the drive that has just ended.
local function read_samples()
    local record = recorder("phantom record")
    if record == nil or record.section_count < 1 then return {} end
    local section, samples = record.sections.first, {}
    if section.frame_size ~= FRAME or section.frames == nil then return {} end
    for i = 0, tonumber(section.frames_end - section.frames) - 1 do
        local frame = section.frames[i]
        local place, angles = frame.position, frame.angles
        samples[i + 1] = {time = frame.time * 1000, x = place[0], y = place[1], z = place[2],
                          a = angles[0], b = angles[1], c = angles[2]}
    end
    return samples
end

-- Typing "lap" during a race goes to the next lap. Such a race has no time that counts.
local has_cheated = false
restomod.hook(symbols.has_typed, function(original, keyboard, word)
    local result = original(keyboard, word)
    if result then has_cheated = true end
    return result
end)

-- Whether the last time trial has no time for this reason.
function finish.has_cheated() return has_cheated end

-- The game does this after the loading and for "repeat the race", and it empties the recording here.
restomod.hook(symbols.reset_race, function(original, race)
    original(race)
    if mhk2.parameters().mode == mhk2.modes.time_trial then ghosts.started() end
end)

local function milliseconds(seconds) return math.floor(seconds * 1000 + 0.5) end

restomod.hook(symbols.update_race, function(original, race, seconds)
    local phase, phases, parameters = race.phase, mhk2.phases, mhk2.parameters()
    if phase == phases.countdown then has_cheated = false end
    local result = original(race, seconds)
    local is_finish = phase == phases.race and race.phase == phases.finished and
                      parameters.mode == mhk2.modes.time_trial
    if not is_finish or has_cheated then return result end

    local car, lap_times, time = mhk2.cars()[1], {}, 0
    for i = 1, mhk2.laps do
        lap_times[i] = milliseconds(car.lap_times[i - 1])
        time = time + lap_times[i]
    end
    ghosts.finished({track = race.track, class = parameters.engine_class + 1, driver = parameters.drivers[0] + 1,
                     laps = mhk2.laps, time = time, lap_times = lap_times}, read_samples())
    return result
end)

-- The player types a name when a time gets into the high scores, and that comes before the button for submitting.
restomod.hook(symbols.add_high_score, function(original, menu, number)
    if mhk2.parameters().mode == mhk2.modes.time_trial then ghosts.suggest_name(mhk2.from_text(menu.typed_name)) end
    original(menu, number)
end)

return finish

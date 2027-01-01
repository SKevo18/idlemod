-- Records the own kart and tells the shared code when it is through the finish.

local ffi = require "ffi"
local ghosts = require "online.ghosts"
local recording = require "online.ghosts.recording"
require "online.motion" -- for the type mp_state
local karts = require "games.mhk_4.races.karts"
local our = require "mod.trial"

local SAMPLE_TIME = 0.1 -- seconds

local recorder = {format = recording.format(1, {
    {"x", "i32", 1000, -5000, 5000}, {"y", "i32", 1000, -5000, 5000}, {"z", "i32", 1000, -5000, 5000},
    {"qx", "i16", 32767}, {"qy", "i16", 32767}, {"qz", "i16", 32767}, {"qw", "i16", 32767},
    {"vx", "i16", 100}, {"vy", "i16", 100}, {"vz", "i16", 100},
    {"steering", "u8", 1, 0, 2}, -- 1 is left and 2 is right
})}

local read = ffi.new("mp_state")

local function add_sample(kart)
    local trial = our.trial
    karts.read(kart, read)
    local steering = kart.controls.left ~= 0 and 1 or kart.controls.right ~= 0 and 2 or 0
    trial.samples[#trial.samples + 1] = {
        time = trial.clock * 1000, x = read.x, y = read.y, z = read.z, qx = read.qx, qy = read.qy, qz = read.qz,
        qw = read.qw, vx = read.vx, vy = read.vy, vz = read.vz, steering = steering,
    }
end

local function milliseconds(seconds) return math.floor(seconds * 1000 + 0.5) end

-- The physics gets to this time in the picture, so a sample after it belongs to this time.
function recorder.before_update(game_race)
    our.trial.clock = game_race.is_running ~= 0 and game_race.time - game_race.start_time or 0
end

function recorder.after_update(game_race)
    local trial = our.trial
    if game_race.is_running == 0 or trial.is_done then return end
    local kart, samples = game_race.karts[our.PLAYER - 1], trial.samples
    if kart.lap_start ~= trial.lap_start then
        trial.lap_times[#trial.lap_times + 1] = milliseconds(kart.lap_start) - milliseconds(trial.lap_start)
        trial.lap_start = kart.lap_start
    end
    local last = samples[#samples]
    local passed = last and trial.clock - last.time / 1000
    local is_finished = kart.finished ~= 0
    if not last or passed >= SAMPLE_TIME or is_finished and passed > 0.002 then add_sample(kart) end
    if not is_finished then return end
    trial.is_done = true
    -- A cheat can end a race without the laps.
    if #trial.lap_times == trial.laps then
        ghosts.finished({track = trial.track, class = trial.class, laps = trial.laps,
                         driver = trial.karts[our.PLAYER].driver, time = milliseconds(kart.finish_time),
                         lap_times = trial.lap_times}, samples)
    end
end

return recorder

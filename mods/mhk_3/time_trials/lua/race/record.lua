-- What the player drives: the samples for a recording, the time and the name.

local ffi = require "ffi"
local ghosts = require "online.ghosts"
local recording = require "online.ghosts.recording"
local driving = require "games.mhk_3.races.driving"
local gui = require "games.mhk_3.ui.gui"
local trial = require "mod.race.trial"
require "online.motion" -- the type mp_state
local symbols = restomod.game.symbols

local PLAYER = trial.PLAYER
local SAMPLE_TIME = 0.1    -- seconds

local format = recording.format(1, {
    {"x", "i16", 64, -500, 500}, {"y", "i16", 64, -500, 500}, {"z", "i16", 64, -500, 500},
    {"qx", "i16", 32767}, {"qy", "i16", 32767}, {"qz", "i16", 32767}, {"qw", "i16", 32767},
    {"vx", "i16", 100}, {"vy", "i16", 100}, {"vz", "i16", 100},
    {"ground", "i16", 64, -500, 500}, -- height below the kart
    {"flags", "u8", 1, 0, 15},        -- of an mp_state
})

local read = ffi.new("mp_state")

local function add_sample(kart)
    local samples = trial.current.samples
    local ground = driving.read(kart, read, trial.current.game)
    samples[#samples + 1] = {
        time = kart.driven_time * 1000, x = read.x, y = read.y, z = read.z, qx = read.qx, qy = read.qy, qz = read.qz,
        qw = read.qw, vx = read.vx, vy = read.vy, vz = read.vz, ground = ground,
        flags = bit.band(read.flags, driving.REVERSING + driving.LEFT + driving.RIGHT),
    }
end

-- Without rounding, so that the hundredths are the ones that the game shows.
local function milliseconds(seconds) return math.floor(seconds * 1000) end

local function finish(game, kart)
    local settings, lap_times = game.settings, {}
    local player = settings.players[PLAYER]
    for lap = 1, settings.laps do lap_times[lap] = milliseconds(player.lap_times[lap - 1]) end
    local run = {track = settings.track + 1, class = settings.engine_class + 1, laps = settings.laps,
                 driver = player.driver + 1, time = milliseconds(kart.driven_time), lap_times = lap_times}
    ghosts.finished(run, trial.current.samples)
end

-- The game works out the time and counts the laps here, once for each picture.
restomod.hook(symbols.count_laps, function(original, game)
    if not trial.current or trial.current.game ~= game then return original(game) end
    local kart = game.karts[PLAYER]
    local was_finished = kart.finished ~= 0
    trial.without_ghost(original, game)
    if was_finished or kart.driven_time == 0 then return end
    local is_finished = kart.finished ~= 0
    local last = trial.current.samples[#trial.current.samples]
    local passed = last and kart.driven_time - last.time / 1000
    if not last then ghosts.started() end
    if not last or passed >= SAMPLE_TIME or is_finished and passed > 0.002 then add_sample(kart) end
    if is_finished then finish(game, kart) end
end)

-- The box begins with the name in the options of the game, and this is the one that nobody has chosen.
local DEFAULT_NAME = "Player 1"

restomod.hook(symbols.save_highscore, function(original, display, event)
    local name = gui.text(display.name_box)
    if trial.current and name ~= DEFAULT_NAME then ghosts.suggest_name(name) end
    return original(display, event)
end)

return {format = format}

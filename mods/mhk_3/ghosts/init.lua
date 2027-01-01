-- Time trials against the ghosts of other players for Moorhuhn Kart 3. The game has time trials but no ghosts. The ghost is
-- a second kart that nobody drives and that follows a recording (runtime/lua/games/mhk_3/races.lua). What counts karts
-- does not see it, so the time trial goes on like one without a ghost and also counts for the high scores of the game.

local ffi = require "ffi"
local ghosts = require "online.ghosts"
local motion = require "online.motion"
local recording = require "online.ghosts.recording"
local races = require "games.mhk_3.races"
local gui = require "games.mhk_3.gui"
local hud = require "games.mhk_3.hud"
local show_page = assert(loadfile(... .. "\\menu.lua"))()
local mhk3 = idlemod.game
local symbols = mhk3.symbols

local PLAYER, GHOST = 0, 1 -- numbers of the karts
local KART_MODELS = 8
local SAMPLE_TIME = 0.1    -- seconds
local TOO_NEAR = 2         -- the ghost would cover the kart of the player
local SOUNDS = 23          -- of a kart

local move_dot, show_dot = idlemod.func(symbols.move_dot), idlemod.func(symbols.show_dot)
local hide_dot = idlemod.func(symbols.hide_dot)

local format = recording.format(1, {
    {"x", "i16", 64, -500, 500}, {"y", "i16", 64, -500, 500}, {"z", "i16", 64, -500, 500},
    {"qx", "i16", 32767}, {"qy", "i16", 32767}, {"qz", "i16", 32767}, {"qw", "i16", 32767},
    {"vx", "i16", 100}, {"vy", "i16", 100}, {"vz", "i16", 100},
    {"ground", "i16", 64, -500, 500}, -- height below the kart
    {"flags", "u8", 1, 0, 15},        -- of an mp_state
})

-- What the player chose on the page: {ghost, puppet, states, times, grounds}. It stays for "Rennen neu starten".
local planned

-- The time trial that is on the track, also one that the menu of the game started: {game, samples, ghost, next}. The ghost
-- is planned or nil, and next is the state that it drives to.
local trial

-- Turns samples into states, their times and the ground. The rotation comes from a stranger and may be none at all.
local function to_states(samples)
    local states, times, grounds = ffi.new("mp_state[?]", #samples), {}, {}
    for i, sample in ipairs(samples) do
        local state = states[i - 1]
        state.x, state.y, state.z = sample.x, sample.y, sample.z
        state.vx, state.vy, state.vz = sample.vx, sample.vy, sample.vz
        local length = math.sqrt(sample.qx ^ 2 + sample.qy ^ 2 + sample.qz ^ 2 + sample.qw ^ 2)
        if length > 0.5 then
            state.qx, state.qy, state.qz, state.qw = sample.qx / length, sample.qy / length, sample.qz / length,
                                                     sample.qw / length
        else
            state.qw = 1
        end
        state.flags, times[i], grounds[i] = sample.flags, sample.time / 1000, sample.ground
    end
    return states, times, grounds
end

-- Seconds since the start. This goes on after the finish, unlike driven_time.
local function clock(game) return game.start_time ~= 0 and game.clock.time - game.start_time or 0 end

local shown = ffi.new("mp_state")

local function is_gone() return clock(trial.game) > trial.ghost.times[#trial.ghost.times] end

local function place_ghost()
    local puppet, states, times, grounds = trial.ghost.puppet, trial.ghost.states, trial.ghost.times, trial.ghost.grounds
    local now = clock(trial.game)
    while trial.next < #times and times[trial.next] <= now do trial.next = trial.next + 1 end
    local a, b = states[trial.next - 2], states[trial.next - 1]
    local start, seconds = times[trial.next - 1], times[trial.next] - times[trial.next - 1]
    local ground = grounds[trial.next - 1]
    if now <= start or motion.is_jump(a, b, seconds, races.KART_LENGTH) then
        ffi.copy(shown, a, ffi.sizeof(shown))
    else
        local part = math.min((now - start) / seconds, 1)
        motion.interpolate(shown, a, b, part, seconds)
        shown.flags, ground = a.flags, ground + (grounds[trial.next] - ground) * part
    end
    races.follow(puppet, shown, ground)
    local at = trial.game.karts[PLAYER].position
    local distance = math.sqrt((shown.x - at.x) ^ 2 + (shown.y - at.y) ^ 2 + (shown.z - at.z) ^ 2)
    puppet.is_out = distance < TOO_NEAR or is_gone()
end

local set_volume = ffi.typeof("void (__thiscall *)(mhk3_sound *, float)")
local function silence(kart)
    local sounds = ffi.cast("mhk3_sound **", ffi.cast("uint8_t *", kart) + ffi.offsetof("mhk3_kart", "engine_sound"))
    for i = 0, SOUNDS - 1 do
        if sounds[i] ~= nil then ffi.cast(set_volume, sounds[i].methods[7])(sounds[i], 0) end
    end
end

-- The same again runs without the menu, so this sees each attempt.
idlemod.hook(symbols.load_race, function(original, game, sounds, device, settings)
    local result = original(game, sounds, device, settings)
    if settings.mode ~= races.modes.time_trial then return result end
    trial = {game = game, samples = {}, ghost = planned and planned.puppet and planned, next = 2}
    if trial.ghost then silence(game.karts[GHOST]) end
    return result
end)

idlemod.hook(symbols.unload_race, function(original, game)
    trial = nil
    return original(game)
end)

-- The end of a pause sets the volume of all karts.
idlemod.hook(symbols.mute_race, function(original, game, off)
    original(game, off)
    if trial and trial.ghost and trial.game == game then silence(game.karts[GHOST]) end
end)

idlemod.hook(symbols.move_kart, function(original, kart, time, seconds)
    if trial and trial.ghost then
        if kart.number == GHOST then
            place_ghost()
        else
            kart.push_depth = 0 -- a contact, and there is only the ghost
        end
    end
    original(kart, time, seconds)
end)

-- Runs a function of the game that must not see the ghost.
local function without_ghost(original, game)
    local count = game.kart_count
    if trial and trial.ghost and trial.game == game then game.kart_count = 1 end
    original(game)
    game.kart_count = count
end

local read = ffi.new("mp_state")

local function add_sample(kart)
    local ground = races.read(kart, read, trial.game)
    trial.samples[#trial.samples + 1] = {
        time = kart.driven_time * 1000, x = read.x, y = read.y, z = read.z, qx = read.qx, qy = read.qy, qz = read.qz,
        qw = read.qw, vx = read.vx, vy = read.vy, vz = read.vz, ground = ground,
        flags = bit.band(read.flags, races.REVERSING + races.LEFT + races.RIGHT),
    }
end

-- Without rounding, so that the hundredths are the ones that the game shows.
local function milliseconds(seconds) return math.floor(seconds * 1000) end

local function finish(game, kart)
    local settings, lap_times = game.settings, {}
    local player = settings.players[PLAYER]
    for lap = 1, settings.laps do lap_times[lap] = milliseconds(player.lap_times[lap - 1]) end
    ghosts.finished({track = settings.track + 1, class = settings.engine_class + 1, laps = settings.laps,
                     driver = player.driver + 1, time = milliseconds(kart.driven_time), lap_times = lap_times}, trial.samples)
end

-- The game works out the time and counts the laps here, once for each picture.
idlemod.hook(symbols.count_laps, function(original, game)
    if not trial or trial.game ~= game then return original(game) end
    local kart = game.karts[PLAYER]
    local was_finished = kart.finished ~= 0
    without_ghost(original, game)
    if was_finished or kart.driven_time == 0 then return end
    local is_finished = kart.finished ~= 0
    local last = trial.samples[#trial.samples]
    local passed = last and kart.driven_time - last.time / 1000
    if not last or passed >= SAMPLE_TIME or is_finished and passed > 0.002 then add_sample(kart) end
    if is_finished then finish(game, kart) end
end)

-- The place "1/1" and the points on the minimap
idlemod.hook(symbols.update_minimap, function(original, game)
    if not trial or trial.game ~= game then return original(game) end
    without_ghost(original, game)
    if not trial.ghost then return end
    local state, is_out = trial.ghost.puppet.state, trial.ghost.puppet.is_out
    if not state or is_out then return hide_dot(game.hud, GHOST) end
    show_dot(game.hud, GHOST)
    move_dot(game.hud, GHOST, state.x, state.z)
end)

-- The box begins with the name in the options of the game, and this is the one that nobody has chosen.
local DEFAULT_NAME = "Player 1"

idlemod.hook(symbols.save_highscore, function(original, display, event)
    local name = gui.text(display.name_box)
    if trial and name ~= DEFAULT_NAME then ghosts.suggest_name(name) end
    return original(display, event)
end)

local show_hud = hud.new()

idlemod.hook(symbols.draw_scene, function(original, scene, time, camera)
    original(scene, time, camera)
    if not trial or not trial.ghost or trial.game.scene ~= scene then return end
    show_hud(trial.game, function(put)
        local state, is_out = trial.ghost.puppet.state, trial.ghost.puppet.is_out
        if not state or is_out then return end
        local x, y, distance = races.nametag(state)
        if x then hud.put_nametags(put, {{slot = 1, text = trial.ghost.name, x = x, y = y, distance = distance}}) end
    end)
end)

local adapter = {
    id = "mhk_3",
    language = "de",
    drivers = races.drivers,
    tracks = races.tracks,
    classes = {"50 ccm", "100 ccm", "150 ccm"},
    laps = {1, 2, 3, 4, 5},
    default_class = 1,
    default_laps = 3,
    format = format,
    menu = show_page,
}

function adapter.phase()
    if not races.menu() then return "busy" end
    planned = nil
    return "menu"
end

function adapter.start(run, ghost)
    local model = races.menu().settings.trial_kart % KART_MODELS
    local karts = {[PLAYER] = {driver = run.driver, kart = model, place = 0}}
    local plan = {}
    if ghost then
        plan = {name = ghost.name, puppet = {}}
        plan.states, plan.times, plan.grounds = to_states(ghost.samples)
        karts[GHOST] = {driver = ghost.driver, kart = (model + 1) % KART_MODELS, place = 1, puppet = plan.puppet}
    end
    races.start {mode = races.modes.time_trial, track = run.track, class = run.class, laps = run.laps, karts = karts,
                 can_restart = true}
    planned = plan
end

ghosts.run(adapter)

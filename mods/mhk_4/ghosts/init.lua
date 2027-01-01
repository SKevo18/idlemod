-- Time trials for Moorhuhn Kart Thunder, which has none itself: a single race without computer karts, upgrades and boxes with
-- items. The ghost is a kart of the game's LAN mode that follows a recording (runtime/lua/games/mhk_4/races.lua).

local ffi = require "ffi"
local ghosts = require "online.ghosts"
local motion = require "online.motion"
local recording = require "online.ghosts.recording"
local races = require "games.mhk_4.races"
local hud = require "games.mhk_4.hud"
local menu = assert(loadfile(... .. "\\menu.lua"))()
local mhk4 = idlemod.game
local symbols = mhk4.symbols

local PLAYER, GHOST = 1, 2 -- places in the list of karts
local SAMPLE_TIME = 0.1    -- seconds
local TRANSPARENCY = 0.5
local KART_MATERIALS = 5   -- without those of the driver, whom the game does not draw half transparent
local KART_LENGTH = 2

local show_boxes = idlemod.func(symbols.show_boxes)

local format = recording.format(1, {
    {"x", "i32", 1000, -5000, 5000}, {"y", "i32", 1000, -5000, 5000}, {"z", "i32", 1000, -5000, 5000},
    {"qx", "i16", 32767}, {"qy", "i16", 32767}, {"qz", "i16", 32767}, {"qw", "i16", 32767},
    {"vx", "i16", 100}, {"vy", "i16", 100}, {"vz", "i16", 100},
    {"steering", "u8", 1, 0, 2}, -- 1 is left and 2 is right
})

-- The time trial that runs now. It is a race for races.start with these fields for each attempt: clock, samples, lap_times,
-- lap_start, is_done, parts of the ghost's kart, and next, the state that the ghost drives to.
local trial

local function our_race() return races.running(trial) end

-- Turns samples into states and their times. The rotation comes from a stranger and may be none at all.
local function to_states(samples)
    local states, times = ffi.new("mp_state[?]", #samples), {}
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
        state.flags, times[i] = sample.steering, sample.time / 1000
    end
    return states, times
end

local shown = ffi.new("mp_state")

local function place_ghost(kart)
    local states, times, clock = trial.states, trial.times, trial.clock
    while trial.next < #times and times[trial.next] <= clock do trial.next = trial.next + 1 end
    local a, b = states[trial.next - 2], states[trial.next - 1]
    local start, seconds = times[trial.next - 1], times[trial.next] - times[trial.next - 1]
    if clock <= start or motion.is_jump(a, b, seconds, KART_LENGTH) then
        ffi.copy(shown, a, ffi.sizeof(shown))
    else
        motion.interpolate(shown, a, b, math.min((clock - start) / seconds, 1), seconds)
    end
    races.move(kart, shown, a.flags == 1, a.flags == 2)
end

local read = ffi.new("mp_state")

local function add_sample(kart)
    races.read(kart, read)
    local steering = kart.controls.left ~= 0 and 1 or kart.controls.right ~= 0 and 2 or 0
    trial.samples[#trial.samples + 1] = {
        time = trial.clock * 1000, x = read.x, y = read.y, z = read.z, qx = read.qx, qy = read.qy, qz = read.qz, qw = read.qw,
        vx = read.vx, vy = read.vy, vz = read.vz, steering = steering,
    }
end

local function milliseconds(seconds) return math.floor(seconds * 1000 + 0.5) end

-- The physics gets to this time in the picture, so a sample after it belongs to this time.
local function before_update(game_race)
    trial.clock = game_race.is_running ~= 0 and game_race.time - game_race.start_time or 0
end

local function after_update(game_race)
    if game_race.is_running == 0 or trial.is_done then return end
    local kart, samples = game_race.karts[PLAYER - 1], trial.samples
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
        ghosts.finished({track = trial.track, class = trial.class, laps = trial.laps, driver = trial.karts[PLAYER].driver,
                         time = milliseconds(kart.finish_time), lap_times = trial.lap_times}, samples)
    end
end

-- The game counts down the timer of a box and shows the box at 0.
local function remove_boxes(game_race)
    show_boxes(game_race, 0)
    for _, name in ipairs {"boxes", "special_boxes"} do
        local first = game_race[name]
        for i = 0, game_race[name .. "_end"] - first - 1 do first[i].timer = -1 end
    end
end

idlemod.hook(symbols.start_race, function(original, game_race)
    original(game_race)
    -- It also runs while the track loads, before the program says that there is a race.
    if not trial or trial.is_over then return end
    trial.clock, trial.samples, trial.lap_times, trial.lap_start = 0, {}, {}, 0
    trial.is_done, trial.next = false, 2
    remove_boxes(game_race)
    if not trial.ghost then return end
    trial.parts = {}
    local kart = game_race.karts[GHOST - 1]
    for i = 0, 64 do
        if kart.shows_part[i] ~= 0 and kart.parts[i] ~= nil then
            kart.parts[i].is_hidden = 1
            trial.parts[#trial.parts + 1] = kart.parts[i]
        end
    end
end)

-- The materials belong to all karts, so the scene draws none of the ghost's parts, and they come after it.
idlemod.hook(symbols.draw_kart, function(original, kart, time, step, camera)
    original(kart, time, step, camera)
    if not our_race() or kart.number ~= GHOST - 1 then return end
    for i = 0, KART_MATERIALS - 1 do kart.materials[i].transparency = TRANSPARENCY end
    for _, part in ipairs(trial.parts) do mhk4.draw_object(part, time, camera) end
    for i = 0, KART_MATERIALS - 1 do kart.materials[i].transparency = 0 end
end)

local nametag -- {root, show}

local function delete_nametag()
    if nametag then mhk4.gui.destroy(nametag.root) end
    nametag = nil
end

idlemod.hook(symbols.draw_projectiles, function(original, list, time, step, camera)
    original(list, time, step, camera)
    local game_race = our_race()
    if not game_race or not trial.ghost then return end
    if not nametag then
        local root, build = hud.create("Ghosts_hud")
        nametag = {root = root, show = hud.nametags(root, build, 1)}
    end
    local x, y, distance
    if not trial.is_gone() then x, y, distance = races.nametag(game_race.karts[GHOST - 1]) end
    nametag.show(x and {{text = trial.ghost.name, x = x, y = y, distance = distance}} or {})
end)

-- The race is over when the player is through the finish. The game notices this a picture late, but it also has the exact
-- time, which is the sum of the laps.
idlemod.hook(symbols.check_finish, function(original, kart, time, laps)
    if not our_race() then return original(kart, time, laps) end
    if kart.number == GHOST - 1 then return 1 end
    local was_finished = kart.finished ~= 0
    local result = original(kart, time, laps)
    if not was_finished and kart.finished ~= 0 then kart.finish_time = kart.lap_start end
    return result
end)

-- The results of the game show the ghost with its time.
idlemod.hook(symbols.show_results, function(original, game_race)
    if our_race() and trial.ghost then
        local kart = game_race.karts[GHOST - 1]
        kart.finished, kart.finish_time = 1, trial.ghost.time / 1000
    end
    return original(game_race)
end)

-- A race without upgrades and items is no highscore of the game. It writes none for a race on a split screen.
idlemod.hook(symbols.record_results, function(original, game_race)
    if not our_race() then return original(game_race) end
    game_race.settings.session = mhk4.sessions.split_screen
    original(game_race)
    game_race.settings.session = trial.session
end)

local adapter = {
    id = "mhk_4",
    language = "de",
    drivers = races.drivers,
    tracks = races.tracks,
    classes = {"50 ccm", "100 ccm", "150 ccm"},
    laps = {3, 5, 8},
    default_class = 1,
    default_laps = 3,
    format = format,
    menu = menu.show,
}

function adapter.phase()
    if not races.is_menu() then return "busy" end
    trial = nil
    return "menu"
end

function adapter.start(run, ghost)
    local new = {
        session = mhk4.sessions.single, track = run.track, class = run.class, laps = run.laps, ghost = ghost,
        karts = {[PLAYER] = {driver = run.driver, name = idlemod.load("ghosts").name, is_player = true}},
        place = place_ghost, before_update = before_update, after_update = after_update, on_delete = delete_nametag,
        is_solid = false, is_ranked = function(slot) return slot == PLAYER end,
    }
    if ghost then
        new.karts[GHOST] = {driver = ghost.driver, name = ghost.name}
        new.states, new.times = to_states(ghost.samples)
    end
    function new.is_gone() return new.clock > new.times[#new.times] end
    races.start(new)
    trial = new
    -- Otherwise the menu would start with the place of an older race.
    mhk4.program().settings.highscore = -1
end

ghosts.run(adapter)

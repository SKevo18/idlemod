-- Time trials against the ghosts of other players in Moorhuhn Kart 2: how the shared code in runtime/lua/ghosts.lua starts
-- a time trial, and how it gets the drive of the player. The game has ghosts of its own, the phantoms. It reads one from
-- a file, so a ghost from the server becomes such a file.
local ffi = require "ffi"
local ghosts = require "online.ghosts"
local recording = require "online.ghosts.recording"
local hud = require "games.mhk_2.hud"
local folder = ...
local mhk2 = idlemod.game
local symbols = mhk2.symbols

local LAPS = 3
local PHASE = {countdown = 1, race = 2, finished = 4}
local TIME_TRIAL = 0           -- parameters.mode
local FRAME = ffi.sizeof("mhk2_phantom_frame")

local adapter = {
    id = "mhk_2",
    drivers = {"Moorhuhn", "Lesshuhn", "Moorfrosch", "Pumpkin", "Schneemann", "Kröt", "Hank"},
    tracks = {"Moorhuhn X", "Winter", "Insel", "Ägypten", "Fabrik", "Bergwerk", "Burg", "Sumpf"},
    classes = {"50 cc", "100 cc", "150 cc"},
    laps = {LAPS},
    default_class = 3, default_laps = LAPS,
    language = "de",
    format = recording.format(1, {
        {"x", "i32", 1000, -2000, 2000}, {"y", "i32", 1000, -2000, 2000}, {"z", "i32", 1000, -2000, 2000},
        {"a", "i16"}, {"b", "i16"}, {"c", "i16"},
    }),
}

assert(loadfile(folder .. "\\menu.lua"))(adapter)

local session                  -- the time trial that this mod started, until the game is back in the menu

function adapter.phase() return mhk2.in_menu() and not session and "menu" or "race" end

-- The file of the ghost -----------------------------------------------------------------------------------------------

-- The game makes the name of the file from this text, the class and the track. An empty name means no phantom. The file
-- is not in the folder of the phantoms, so the files of the player stay as they are. The name has no letters that the
-- game could read in another way than this script.
local FILE = "data\\ghost.mhk2"
os.remove(FILE) -- it is still there if the game crashed in a race
local file_name = ffi.new("char[?]", #FILE + 1)
local push_name = "68" .. ffi.string(ffi.new("uint32_t[1]", tonumber(ffi.cast("uintptr_t", file_name))), 4)
    :gsub(".", function(c) return (" %02X"):format(c:byte()) end)
local use_own_file = idlemod.patches{
    {0x409B39, "68 F8 5E 59 00", push_name}, -- at the start of a race
    {0x4072F9, "68 F8 5E 59 00", push_name}, -- "repeat the race"
}

local GOES_ON, STEP, SOON = 3, 0.2, 0.005      -- frames after the end, seconds between them, and almost no time
local BELOW, LATER = -5000, 36000              -- a height where nothing is, and seconds that no race takes
local MAX_SPEED = 80                           -- units each second, a longer step is a set-back

-- The frames of the game for the samples of a ghost. The game shows the place one frame late, but not the angles, so each
-- frame gets the place of the next one. After the last frame the game would put the ghost back on the grid, so the kart
-- drives through the finish here and then goes to where nobody sees it.
local function to_frames(samples)
    local last, before = samples[#samples], samples[#samples - 1]
    local seconds = (last.time - before.time) / 1000
    local speed = {}
    for i, axis in ipairs{"x", "y", "z"} do speed[i] = (last[axis] - before[axis]) / seconds end
    if math.sqrt(speed[1] ^ 2 + speed[2] ^ 2 + speed[3] ^ 2) > MAX_SPEED then speed = {0, 0, 0} end

    local times, places = {}, {}
    for i, sample in ipairs(samples) do times[i], places[i] = sample.time / 1000, {sample.x, sample.y, sample.z} end
    local count, x, y, z = #samples, last.x, last.y, last.z
    local function add(time, ...) times[#times + 1], places[#places + 1] = time, {...} end
    for i = 1, GOES_ON do
        add(times[count] + i * STEP, x + speed[1] * i * STEP, y + speed[2] * i * STEP, z + speed[3] * i * STEP)
    end
    -- The game draws a curve through the places, so the way down only bends it for the time between these frames.
    local stop = #times
    add(times[stop] + SOON, unpack(places[stop]))
    for i = 2, 4 do add(times[stop] + i * SOON, x, BELOW, z) end
    add(times[stop] + LATER, x, BELOW, z)

    local frames = ffi.new("mhk2_phantom_frame[?]", #times)
    for i, time in ipairs(times) do
        local angles = samples[math.min(i, count)]
        frames[i - 1] = {time, places[i + 1] or places[i], {angles.a, angles.b, angles.c}}
    end
    return frames, #times
end

local MAX_TIME = 3600 -- seconds. In a longer race a float cannot tell two of the frames above apart.

local function new_header(run, ghost)
    local header = ffi.new("mhk2_phantom")
    header.version, header.edition = "V1.0", 2
    ffi.fill(header.machine, 0x20, 0x2D)
    header.track, header.engine_class, header.driver = run.track, run.class - 1, ghost.driver - 1
    header.time = ghost.time / 1000
    for i = 1, LAPS do header.lap_times[i - 1] = (ghost.lap_times[i] or 0) / 1000 end
    return header
end

local function write_file(header, samples)
    local frames, count = to_frames(samples)
    local size = count * FRAME
    local file = assert(io.open(FILE, "wb"))
    file:write(ffi.string(header, ffi.sizeof(header)), ffi.string(ffi.new("int32_t[2]", 1, 3), 8), "car\0",
               ffi.string(ffi.new("int32_t[2]", FRAME, size), 8), ffi.string(frames, size))
    file:close()
end

-- The race -------------------------------------------------------------------------------------------------------------

function adapter.start(run, ghost)
    local parameters = mhk2.parameters()
    local header
    if ghost then
        assert(ghost.time < MAX_TIME * 1000, "the race of the ghost is too long")
        header = new_header(run, ghost)
        write_file(header, ghost.samples)
    end

    adapter.close_menu()
    local entry = parameters.phantoms[run.class - 1] + (run.track - 1)
    session = {ghost = ghost, header = header, saved = mhk2.save_parameters(), entry = entry,
               player_entry = ffi.new("mhk2_phantom", entry[0]), player_phantom = ffi.new("mhk2_phantom", parameters.phantom)}
    ffi.copy(file_name, ghost and FILE or "")
    use_own_file(true)
    parameters.mode, parameters.engine_class, parameters.track = TIME_TRIAL, run.class - 1, run.track - 1
    parameters.drivers[0] = run.driver - 1
    mhk2.start_race(mhk2.menu())
end

-- The driver of a phantom comes from the list in the parameters and not from its file. The game saves the parameters
-- before and after each race, so the entry of the player is only away in between.
idlemod.hook(symbols.load_race, function(original, race)
    if session and session.header then session.entry[0] = session.header end
    return original(race)
end)

idlemod.hook(symbols.exit_race, function(original, race)
    if session then
        mhk2.restore_parameters(session.saved)
        session.entry[0], mhk2.parameters().phantom = session.player_entry, session.player_phantom
        use_own_file(false)
        if session.ghost then os.remove(FILE) end
        session = nil
    end
    return original(race)
end)

local recorder = idlemod.func(symbols.recorder)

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
idlemod.hook(symbols.has_typed, function(original, keyboard, word)
    local result = original(keyboard, word)
    if result then has_cheated = true end
    return result
end)

local function milliseconds(seconds) return math.floor(seconds * 1000 + 0.5) end

idlemod.hook(symbols.update_race, function(original, race, seconds)
    local phase, parameters = race.phase, mhk2.parameters()
    if phase == PHASE.countdown then has_cheated = false end
    local result = original(race, seconds)
    local is_finish = phase == PHASE.race and race.phase == PHASE.finished and parameters.mode == TIME_TRIAL
    if not is_finish or has_cheated then return result end

    local car, lap_times, time = mhk2.cars()[1], {}, 0
    for i = 1, LAPS do
        lap_times[i] = milliseconds(car.lap_times[i - 1])
        time = time + lap_times[i]
    end
    ghosts.finished({track = race.track, class = parameters.engine_class + 1, driver = parameters.drivers[0] + 1,
                     laps = LAPS, time = time, lap_times = lap_times}, read_samples())
    return result
end)

-- The player types a name when a time gets into the high scores, and that comes before the button for submitting.
idlemod.hook(symbols.add_high_score, function(original, menu, number)
    if mhk2.parameters().mode == TIME_TRIAL then ghosts.suggest_name(mhk2.from_text(menu.typed_name)) end
    original(menu, number)
end)

-- The kart of the ghost ------------------------------------------------------------------------------------------------

-- Without a phantom, its kart would stand on the grid.
idlemod.hook(symbols.draw_car, function(original, car)
    if not (session and not session.ghost and car.is_phantom) then original(car) end
end)

hud.on_draw(function()
    local race = session and session.ghost and mhk2.race()
    if not race or race.phase < PHASE.countdown or race.phase > PHASE.finished then return end
    for _, car in ipairs(mhk2.cars()) do
        if car.is_phantom and car.position[1] > BELOW / 2 then
            local x, y, distance = hud.place_above(car)
            if x then hud.nametag(session.ghost.name, x, y, distance) end
        end
    end
end)

ghosts.run(adapter)

-- The file with the ghost of a race. The game has ghosts of its own, the phantoms. It reads one from a file, so a ghost
-- from the server becomes such a file.
local ffi = require "ffi"
local values = require "lib.values"
local mhk2 = restomod.game

local FRAME = ffi.sizeof("mhk2_phantom_frame")

-- The game makes the name of the file from this text, the class and the track. An empty name means no phantom. The file
-- is not in the folder of the phantoms, so the files of the player stay as they are. The name has no letters that the
-- game could read in another way than this script.
local FILE = "data\\ghost.mhk2"
os.remove(FILE) -- it is still there if the game crashed in a race
local file_name = ffi.new("char[?]", #FILE + 1)
local push_name = "68 " .. values.to_code(file_name)
local use_own_file = restomod.patches{
    {0x409B39, "68 F8 5E 59 00", push_name}, -- at the start of a race
    {0x4072F9, "68 F8 5E 59 00", push_name}, -- "repeat the race"
}

local GOES_ON, STEP, SOON = 3, 0.2, 0.005      -- frames after the end, seconds between them, and almost no time
local BELOW, LATER = -5000, 36000              -- a height where nothing is, and seconds that no race takes
local MAX_SPEED = 80                           -- units each second, a longer step is a set-back

-- The frames of the game for the samples of a ghost. The game shows the place one frame late, but not the angles, so
-- each frame gets the place of the next one. After the last frame the game would put the ghost back on the grid, so the
-- kart drives through the finish here and then goes to where nobody sees it.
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
    for i = 1, mhk2.laps do header.lap_times[i - 1] = (ghost.lap_times[i] or 0) / 1000 end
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

local phantom_file = {BELOW = BELOW}

-- Returns the header of the file, which the list of phantoms needs too.
function phantom_file.write(run, ghost)
    assert(ghost.time < MAX_TIME * 1000, "the race of the ghost is too long")
    local header = new_header(run, ghost)
    write_file(header, ghost.samples)
    return header
end

-- From now on the game takes this file, or no phantom at all.
function phantom_file.use(has_ghost)
    ffi.copy(file_name, has_ghost and FILE or "")
    use_own_file(true)
end

function phantom_file.stop_using(has_ghost)
    use_own_file(false)
    if has_ghost then os.remove(FILE) end
end

return phantom_file

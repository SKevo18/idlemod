-- The recording of a time trial as bytes. Recordings come from strangers, and games believe everything that they read
-- from memory. So all numbers are whole and have limits, and decode refuses a recording that breaks one of them.

local ffi = require "ffi"

ffi.cdef [[
typedef struct __attribute__((packed)) {
    char magic[4];
    uint8_t version, track, class, laps, driver, lap_times; // the last one is a count
    uint32_t time, samples;                                 // milliseconds, count
} ghosts_head;
]]

local MAGIC = "IMGH"
local HEAD = ffi.sizeof("ghosts_head")
local MAX_SAMPLES, MAX_STEP, MAX_LAPS = 40000, 5000, 20
local TIME_ERROR = 1500 -- milliseconds between the last sample and the time of the run

local TYPES = {
    i8 = {"int8_t", -2 ^ 7, 2 ^ 7 - 1}, u8 = {"uint8_t", 0, 2 ^ 8 - 1},
    i16 = {"int16_t", -2 ^ 15, 2 ^ 15 - 1}, u16 = {"uint16_t", 0, 2 ^ 16 - 1},
    i32 = {"int32_t", -2 ^ 31, 2 ^ 31 - 1}, u32 = {"uint32_t", 0, 2 ^ 32 - 1},
}

local recording = {}

-- Describes the samples of a game. Each field is {name, type, scale, lowest, highest}. The type is i8 to u32, a value is
-- stored as value * scale, and the limits are for the value itself. Without limits, everything that the type can hold is
-- fine. What is further away is stored as the limit. A new version makes the game refuse older recordings.
function recording.format(version, fields)
    local members, limits = {"uint16_t step;"}, {}
    for i, field in ipairs(fields) do
        local name, kind, scale, lowest, highest = unpack(field)
        local ctype, minimum, maximum = unpack(TYPES[kind] or error("a type is i8, u8, i16, u16, i32 or u32", 2))
        members[#members + 1] = ("%s %s;"):format(ctype, name)
        scale = scale or 1
        limits[i] = {name = name, scale = scale,
                     lowest = math.max(math.ceil((lowest or -math.huge) * scale), minimum),
                     highest = math.min(math.floor((highest or math.huge) * scale), maximum)}
    end
    local sample = ffi.typeof("struct __attribute__((packed)) {" .. table.concat(members, " ") .. "}")
    local size, list = ffi.sizeof(sample), ffi.typeof("$[?]", sample)
    local format = {}

    -- run is {track, class, laps, driver, time = milliseconds, lap_times = {milliseconds, ...} or nil}, and each sample is
    -- {time = milliseconds since the start, name = value, ...}.
    function format.encode(run, samples)
        local lap_times = run.lap_times or {}
        local head = ffi.new("ghosts_head", MAGIC, version, run.track, run.class, run.laps, run.driver, #lap_times, run.time,
                             #samples)
        local laps, records, last = ffi.new("uint32_t[?]", #lap_times, lap_times), list(#samples), 0
        for i, values in ipairs(samples) do
            local record, time = records[i - 1], math.floor(values.time + 0.5)
            record.step, last = math.min(math.max(time - last, 0), 65535), time
            for _, field in ipairs(limits) do
                local number = math.floor(values[field.name] * field.scale + 0.5)
                if number ~= number then number = 0 end -- memory that the game has not filled yet
                record[field.name] = math.min(math.max(number, field.lowest), field.highest)
            end
        end
        return ffi.string(head, HEAD) .. ffi.string(laps, 4 * #lap_times) .. ffi.string(records, size * #samples)
    end

    -- Gives the samples and the times of the laps, or nil and the reason. The run says what the recording has to be.
    function format.decode(bytes, run)
        if #bytes < HEAD then return nil, "too short" end
        local head = ffi.new("ghosts_head")
        ffi.copy(head, bytes, HEAD)
        if ffi.string(head.magic, 4) ~= MAGIC then return nil, "not a recording" end
        if head.version ~= version then return nil, "another version" end
        if head.track ~= run.track or head.class ~= run.class or head.laps ~= run.laps or head.driver ~= run.driver
            or head.time ~= run.time then return nil, "not the recording of this run" end
        local count, laps = head.samples, head.lap_times
        if count < 2 or count > MAX_SAMPLES or laps > MAX_LAPS then return nil, "wrong counts" end
        if #bytes ~= HEAD + 4 * laps + size * count then return nil, "wrong length" end

        local numbers, lap_times, sum = ffi.new("uint32_t[?]", laps), {}, 0
        ffi.copy(numbers, ffi.cast("const char *", bytes) + HEAD, 4 * laps)
        for i = 1, laps do
            lap_times[i], sum = numbers[i - 1], sum + numbers[i - 1]
            if lap_times[i] == 0 then return nil, "a lap without time" end
        end
        if laps > 0 and math.abs(sum - run.time) > 100 then return nil, "the laps do not fit the time" end

        local records, samples, time = list(count), {}, 0
        ffi.copy(records, ffi.cast("const char *", bytes) + HEAD + 4 * laps, size * count)
        for i = 1, count do
            local record = records[i - 1]
            if record.step > MAX_STEP or i > 1 and record.step == 0 then return nil, "a wrong step" end
            time = time + record.step
            local values = {time = time}
            for _, field in ipairs(limits) do
                local number = record[field.name]
                if number < field.lowest or number > field.highest then return nil, "a wrong " .. field.name end
                values[field.name] = number / field.scale
            end
            samples[i] = values
        end
        if math.abs(time - run.time) > TIME_ERROR then return nil, "the samples do not fit the time" end
        return samples, lap_times
    end

    return format
end

return recording

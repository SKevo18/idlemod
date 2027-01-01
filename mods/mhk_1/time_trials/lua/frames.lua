-- The frames of a run, between the ones of the game and the samples of a recording.

local ffi = require "ffi"
local recording = require "online.ghosts.recording"
local call = restomod.game.functions

-- The motions of Animations.ini. Each model has them in another order, so a recording has positions in this list. The
-- first one is what a kart does that has no motion.
local MOTIONS = {"27", "01", "01f", "02", "02f", "03", "04", "05", "06", "07", "08", "09", "10", "11", "11b", "11c",
                 "11f", "11s", "13", "16", "22", "22b", "22f", "23", "24", "25", "28"}

local frames = {}

frames.format = recording.format(1, {
    {"x", "i32", 10, -20000, 20000}, {"y", "i32", 10, -20000, 20000}, {"height", "i16", 10, -3000, 3000},
    {"yaw", "i32", 10, -100000, 100000}, -- degrees, which go on counting after 360
    {"motion", "u8", 1, 1, #MOTIONS}, {"frame", "u16", 1, 0, 1000},
})

-- The motions of the model of a kart. The first result is a list of {position in MOTIONS, frames} from 0 on, and the
-- second one has the numbers by position. The names have a prefix for the driver, such as "ALK_11b".
local function motions_of(entity)
    local motions = restomod.follow("mhk_motions *", ffi.cast("uint8_t *", entity) + 0x54, 0, 0x40, 0xBC)
    if not motions or motions[0] == nil then return {}, {} end
    local list, numbers, positions = {}, {}, {}
    for position, name in ipairs(MOTIONS) do positions[name] = position end
    for number = 0, motions[0].count - 1 do
        local entry = motions[0].list[number]
        local name = ffi.string(entry.name, ffi.sizeof(entry.name)):match("^%a+_(%w+)")
        local position = name and positions[name:lower()]
        if position then
            list[number] = {position, math.max(entry.frames, 0)}
            numbers[position] = numbers[position] or number
        end
    end
    return list, numbers
end

-- Gives the phantom of the track the driving of our ghost.
function frames.fill(phantom, samples)
    local list, numbers = motions_of(phantom.entity)
    if not numbers[1] then error("the model of the ghost has no motions") end
    local all, frame = phantom.frames, ffi.new("mhk_ghost_frame", {{1}, {2}})
    all.last = all.first
    for _, sample in ipairs(samples) do
        local number = numbers[sample.motion] or numbers[1]
        frame.position.x, frame.position.y, frame.position.height = sample.x, sample.y, sample.height
        frame.rotation.yaw = sample.yaw
        frame.animation, frame.animation_frame = number, math.min(sample.frame, list[number][2])
        frame.time = sample.time / 1000
        call.insert_frame(all, all.last, frame)
    end
end

-- What the game has recorded.
function frames.read(recorded, entity)
    local list, samples = motions_of(entity), {}
    local first = recorded.frames.first
    for i = 0, tonumber(recorded.frames.last - first) - 1 do
        local frame = first[i]
        local entry = list[frame.animation] or {1, 0}
        local sample = {time = math.floor(frame.time * 1000 + 0.5), x = frame.position.x, y = frame.position.y,
                        height = frame.position.height, yaw = frame.rotation.yaw, motion = entry[1],
                        frame = math.max(0, math.min(frame.animation_frame, entry[2]))}
        -- The one at the finish can come right after the one before.
        local before = samples[#samples]
        samples[before and before.time >= sample.time and #samples or #samples + 1] = sample
    end
    return samples
end

return frames

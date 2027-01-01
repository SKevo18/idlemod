-- What the players tell each other about their karts, and the karts of the others that follow it.

local ffi = require "ffi"
local lan_karts = require "games.mhk_4.races.karts"
local our = require "mod.session"
local items = require "mod.race.items"
local mhk4 = restomod.game
local symbols = mhk4.symbols

-- What the owner of a kart adds to an mp_state
ffi.cdef [[
typedef struct {
    uint32_t animations;        // one bit for each that runs
    uint32_t finish_time;       // in ms, because a float from the network can be a NaN that breaks LuaJIT
    int8_t lap;                 // as the game counts it, 0 before the start line
    uint8_t checkpoint;
} mhk4_extra;
]]
local FINISHED, RAMS, LEFT, RIGHT = 1, 2, 4, 8

-- Animations that a puppet copies, with their speed and the time to fade. The game itself starts the others on every
-- kart, such as those for steering, for overtaking and after the finish.
local ANIMATIONS = {
    [0] = {1, 0.1}, [3] = {1, 0.1}, [4] = {1, 0.1}, [5] = {1, 0.1}, [6] = {1, 0.1}, [13] = {1, 0}, [14] = {1, 0},
    [18] = {1, 0}, [19] = {1, 0.33}, [20] = {1, 0.2}, [21] = {1, 0}, [22] = {1, 0}, [23] = {1, 0}, [24] = {1, 0},
    [25] = {1, 0}, [26] = {1, 0}, [27] = {1, 0}, [28] = {0.5, 0}, [29] = {1, 0},
}

local play_animation = restomod.func(symbols.play_animation)
local stop_animation = restomod.func(symbols.stop_animation)
local track_position = restomod.func(symbols.track_position)

local karts = {}

local position = ffi.new("float[3]")

-- Laps and the part of the lap, as the game compares them for the ranks
local function progress_of(game_race, kart)
    position[0], position[1], position[2] = kart.x, kart.y, kart.z
    return kart.lap + track_position(game_race.track_map, position) / 256
end

function karts.read(_, state)
    local game_race, kart = mhk4.race(), mhk4.player()
    lan_karts.read(kart, state)
    state.progress = progress_of(game_race, kart)
    state.lap, state.item = math.max(kart.lap - 1, 0), kart.item

    local controls = kart.controls
    state.flags = (kart.finished ~= 0 and FINISHED or 0) + (kart.ram_ticks > 0 and RAMS or 0)
                  + (controls.left ~= 0 and LEFT or 0) + (controls.right ~= 0 and RIGHT or 0)
    local extra = ffi.cast("mhk4_extra *", state.extra)
    for i in pairs(ANIMATIONS) do
        if kart.animations[i].active ~= 0 then extra.animations = extra.animations + 2 ^ i end
    end
    extra.finish_time, extra.lap, extra.checkpoint = kart.finish_time * 1000, kart.lap, kart.checkpoint
end

local function copy_animations(kart, puppet, wanted)
    for i, how in pairs(ANIMATIONS) do
        local mask = 2 ^ i
        local is_wanted, was_wanted = bit.band(wanted, mask) ~= 0, bit.band(puppet.animations, mask) ~= 0
        if is_wanted ~= was_wanted and kart.animation_data[i] ~= nil then
            if is_wanted then
                play_animation(kart, i, how[1], how[2], how[2], 10000, 1, 0, 0)
            else
                stop_animation(kart, i, -1, 0)
            end
        end
    end
    puppet.animations = wanted
end

-- Moves the kart of another player, once for each picture.
function karts.place(kart, slot)
    local puppet, state = our.session.puppets[slot], our.session.race:state(slot)
    if state == nil then
        -- The LAN mode forgets the direction of the grid.
        ffi.copy(kart.forward, mhk4.player().forward, ffi.sizeof(kart.forward))
        ffi.copy(kart.side, mhk4.player().side, ffi.sizeof(kart.side))
        return
    end
    local flags = state.flags
    lan_karts.move(kart, state, bit.band(flags, LEFT) ~= 0, bit.band(flags, RIGHT) ~= 0)
    local extra = ffi.cast("const mhk4_extra *", state.extra)
    copy_animations(kart, puppet, extra.animations)

    -- Puppets drive through the checkpoints themselves. The lap of the owner is a bit ahead of the place where the
    -- puppet is, so it only counts when the two do not agree for a while.
    local clock = mhk4.race().time
    if kart.lap == extra.lap then
        puppet.lap_agreed = clock
    elseif clock - (puppet.lap_agreed or clock) > 1 then
        kart.lap, kart.checkpoint = extra.lap, extra.checkpoint % 3
    end
    puppet.lap_agreed = puppet.lap_agreed or clock

    puppet.finish_time = bit.band(flags, FINISHED) ~= 0 and extra.finish_time / 1000 or nil

    if bit.band(flags, RAMS) ~= 0 then items.ram(kart, slot) end
end

-- The owner of a kart knows when it is through the finish line.
restomod.hook(symbols.check_finish, function(original, kart, time, laps)
    local slot = our.puppet_slot(kart)
    if not slot then return original(kart, time, laps) end
    local finish_time = our.session.puppets[slot].finish_time
    if not finish_time then return 0 end
    if kart.finished == 0 then
        kart.lap = laps + 1
        original(kart, time, laps)
        kart.finish_time = finish_time
    end
    return 1
end)

return karts

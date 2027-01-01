-- The ghost, a second kart that nobody drives and that follows a recording. It is silent and nobody can touch it.

local ffi = require "ffi"
local motion = require "online.motion"
local driving = require "games.mhk_3.races.driving"
local puppets = require "games.mhk_3.races.puppets"
local races = require "games.mhk_3.races"
local trial = require "mod.race.trial"
local symbols = restomod.game.symbols

local PLAYER, GHOST = trial.PLAYER, trial.GHOST
local TOO_NEAR = 2         -- the ghost would cover the kart of the player
local SOUNDS = 23          -- of a kart

local ghost = {}

-- Turns samples into states, their times and the ground. The rotation comes from a stranger and may be none at all.
function ghost.to_states(samples)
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

local function place_ghost()
    local current = trial.current
    local plan = current.ghost
    local puppet, states, times, grounds = plan.puppet, plan.states, plan.times, plan.grounds
    local now = clock(current.game)
    while current.next < #times and times[current.next] <= now do current.next = current.next + 1 end
    local a, b = states[current.next - 2], states[current.next - 1]
    local start, seconds = times[current.next - 1], times[current.next] - times[current.next - 1]
    local ground = grounds[current.next - 1]
    if now <= start or motion.is_jump(a, b, seconds, driving.KART_LENGTH) then
        ffi.copy(shown, a, ffi.sizeof(shown))
    else
        local part = math.min((now - start) / seconds, 1)
        motion.interpolate(shown, a, b, part, seconds)
        shown.flags, ground = a.flags, ground + (grounds[current.next] - ground) * part
    end
    puppets.follow(puppet, shown, ground)
    local at = current.game.karts[PLAYER].position
    local distance = math.sqrt((shown.x - at.x) ^ 2 + (shown.y - at.y) ^ 2 + (shown.z - at.z) ^ 2)
    puppet.is_out = distance < TOO_NEAR or now > times[#times]
end

local set_volume = ffi.typeof("void (__thiscall *)(mhk3_sound *, float)")
local function silence(kart)
    local sounds = ffi.cast("mhk3_sound **", ffi.cast("uint8_t *", kart) + ffi.offsetof("mhk3_kart", "engine_sound"))
    for i = 0, SOUNDS - 1 do
        if sounds[i] ~= nil then ffi.cast(set_volume, sounds[i].methods[7])(sounds[i], 0) end
    end
end

-- The same again runs without the menu, so this sees each attempt.
restomod.hook(symbols.load_race, function(original, game, sounds, device, settings)
    local result = original(game, sounds, device, settings)
    if settings.mode ~= races.modes.time_trial then return result end
    local plan = trial.planned
    trial.current = {game = game, samples = {}, ghost = plan and plan.puppet and plan, next = 2}
    if trial.current.ghost then silence(game.karts[GHOST]) end
    return result
end)

restomod.hook(symbols.unload_race, function(original, game)
    trial.current = nil
    return original(game)
end)

-- The end of a pause sets the volume of all karts.
restomod.hook(symbols.mute_race, function(original, game, off)
    original(game, off)
    local current = trial.current
    if current and current.ghost and current.game == game then silence(game.karts[GHOST]) end
end)

restomod.hook(symbols.move_kart, function(original, kart, time, seconds)
    if trial.current and trial.current.ghost then
        if kart.number == GHOST then
            place_ghost()
        else
            kart.push_depth = 0 -- a contact, and there is only the ghost
        end
    end
    original(kart, time, seconds)
end)

return ghost

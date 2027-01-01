-- How a kart of Moorhuhn Kart 3 drives, as an mp_state (runtime/lua/online/motion.lua).

local ffi = require "ffi"
local geometry = require "lib.geometry"

local driving = {
    STEP = 0.01,                    -- seconds of a step of the physics
    KART_LENGTH = 2.5,
    -- Bits in the flags of an mp_state
    FINISHED = 1, REVERSING = 2, LEFT = 4, RIGHT = 8,
}
local STEP = driving.STEP

-- Methods without arguments of the controls
local get_control = ffi.typeof("int (__thiscall *)(void *)")
local function control(kart, index)
    return ffi.cast(get_control, ffi.cast("void ***", kart.controls)[0][index])(kart.controls)
end

local function speed_of(kart)
    if kart.pressed_time ~= 0 or kart.crushed_time ~= 0 or kart.fall_time ~= 0 then return 0, 0, 0 end
    local at, before = kart.position, kart.before
    return (at.x - before.x) / STEP, (at.y - before.y) / STEP, (at.z - before.z) / STEP
end

-- Fills the place, rotation, speed and flags of an mp_state from a kart, and returns the height of the ground below it.
function driving.read(kart, state, game)
    local m = kart.matrix
    local has_moved = game.time > 0 -- before the first step, some fields hold what was in the memory before
    local size = math.sqrt(m[0] ^ 2 + m[1] ^ 2 + m[2] ^ 2)
    if size == 0 then size = 1 end
    state.x, state.y, state.z = kart.position.x, kart.position.y, kart.position.z
    state.qx, state.qy, state.qz, state.qw = geometry.to_quaternion(
        m[0] / size, m[1] / size, m[2] / size, m[4] / size, m[5] / size, m[6] / size,
        m[8] / size, m[9] / size, m[10] / size)
    if has_moved then state.vx, state.vy, state.vz = speed_of(kart) end
    state.flags = (kart.finished ~= 0 and driving.FINISHED or 0) + (kart.is_reversing ~= 0 and driving.REVERSING or 0)
        + (control(kart, 0) ~= 0 and driving.LEFT or 0) + (control(kart, 1) ~= 0 and driving.RIGHT or 0)
    return has_moved and kart.shadow or kart.position.y
end

return driving

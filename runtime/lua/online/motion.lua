-- Where a kart is and how it moves from one known state to the next, for karts that somebody else has driven.

local ffi = require "ffi"
local geometry = require "lib.geometry"

ffi.cdef [[
typedef struct {
    float x, y, z;            // position
    float qx, qy, qz, qw;     // rotation, normalized
    float vx, vy, vz;         // units of the game per second
    float progress;           // grows with the way that was driven
    int8_t lap, item;
    uint8_t flags, _;
    uint8_t extra[24];
} mp_state;
]]

local motion = {}

local function distance(a, b) return math.sqrt((a.x - b.x) ^ 2 + (a.y - b.y) ^ 2 + (a.z - b.z) ^ 2) end

local JUMP = 6 -- kart lengths; what is further away than the speed explains is a new place

-- A step between two states that is much longer than the speed allows, for example back onto the track.
function motion.is_jump(from, to, seconds, kart_length)
    local speed = math.max(math.sqrt(from.vx ^ 2 + from.vy ^ 2 + from.vz ^ 2), math.sqrt(to.vx ^ 2 + to.vy ^ 2 + to.vz ^ 2))
    return distance(from, to) > speed * seconds * 2 + kart_length * JUMP
end

local function set_rotation(out, x, y, z, w)
    local length = math.sqrt(x * x + y * y + z * z + w * w)
    out.qx, out.qy, out.qz, out.qw = x / length, y / length, z / length, w / length
end

-- Between two states, on a curve that has the right place and speed at both ends. The part goes from 0 to 1, and the
-- seconds are the time between the states.
function motion.interpolate(out, a, b, part, seconds)
    local t2, t3 = part * part, part * part * part
    local pa, va, pb, vb = 2 * t3 - 3 * t2 + 1, (t3 - 2 * t2 + part) * seconds, 3 * t2 - 2 * t3, (t3 - t2) * seconds
    for _, axis in ipairs {"x", "y", "z"} do
        local speed = "v" .. axis
        out[axis] = a[axis] * pa + a[speed] * va + b[axis] * pb + b[speed] * vb
        out[speed] = a[speed] + (b[speed] - a[speed]) * part
    end
    local sign = a.qx * b.qx + a.qy * b.qy + a.qz * b.qz + a.qw * b.qw < 0 and -part or part
    set_rotation(out, a.qx * (1 - part) + b.qx * sign, a.qy * (1 - part) + b.qy * sign,
                 a.qz * (1 - part) + b.qz * sign, a.qw * (1 - part) + b.qw * sign)
    out.progress = a.progress + (b.progress - a.progress) * part
end

-- After the last state, where the kart keeps its speed and goes on turning like before.
function motion.extrapolate(out, before, last, turn_seconds, seconds)
    local tx, ty, tz, tw = 0, 0, 0, 1
    if before then
        tx, ty, tz, tw = geometry.multiply(last.qx, last.qy, last.qz, last.qw, -before.qx, -before.qy, -before.qz, before.qw)
        if tw < 0 then tx, ty, tz, tw = -tx, -ty, -tz, -tw end
        local part = seconds / turn_seconds
        tx, ty, tz = tx * part, ty * part, tz * part -- right for the small angles between two states
        local length = math.sqrt(tx * tx + ty * ty + tz * tz + tw * tw)
        tx, ty, tz, tw = tx / length, ty / length, tz / length, tw / length
    end
    local vx, vy, vz = geometry.rotate(tx, ty, tz, tw, last.vx, last.vy, last.vz)
    out.x = last.x + (last.vx + vx) / 2 * seconds
    out.y = last.y + (last.vy + vy) / 2 * seconds
    out.z = last.z + (last.vz + vz) / 2 * seconds
    out.vx, out.vy, out.vz = vx, vy, vz
    set_rotation(out, geometry.multiply(tx, ty, tz, tw, last.qx, last.qy, last.qz, last.qw))
    out.progress = last.progress
end

return motion

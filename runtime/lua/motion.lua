-- Where a kart is and how it moves from one known state to the next, for karts that somebody else has driven.

local ffi = require "ffi"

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

local function multiply(ax, ay, az, aw, bx, by, bz, bw)
    return aw * bx + ax * bw + ay * bz - az * by, aw * by - ax * bz + ay * bw + az * bx,
           aw * bz + ax * by - ay * bx + az * bw, aw * bw - ax * bx - ay * by - az * bz
end

local function rotate(qx, qy, qz, qw, x, y, z)
    local tx, ty, tz = 2 * (qy * z - qz * y), 2 * (qz * x - qx * z), 2 * (qx * y - qy * x)
    return x + qw * tx + qy * tz - qz * ty, y + qw * ty + qz * tx - qx * tz, z + qw * tz + qx * ty - qy * tx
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
        tx, ty, tz, tw = multiply(last.qx, last.qy, last.qz, last.qw, -before.qx, -before.qy, -before.qz, before.qw)
        if tw < 0 then tx, ty, tz, tw = -tx, -ty, -tz, -tw end
        local part = seconds / turn_seconds
        tx, ty, tz = tx * part, ty * part, tz * part -- right for the small angles between two states
        local length = math.sqrt(tx * tx + ty * ty + tz * tz + tw * tw)
        tx, ty, tz, tw = tx / length, ty / length, tz / length, tw / length
    end
    local vx, vy, vz = rotate(tx, ty, tz, tw, last.vx, last.vy, last.vz)
    out.x = last.x + (last.vx + vx) / 2 * seconds
    out.y = last.y + (last.vy + vy) / 2 * seconds
    out.z = last.z + (last.vz + vz) / 2 * seconds
    out.vx, out.vy, out.vz = vx, vy, vz
    set_rotation(out, multiply(tx, ty, tz, tw, last.qx, last.qy, last.qz, last.qw))
    out.progress = last.progress
end

-- Where a point of the world is in the picture: x, y in pixels and the distance from the camera, or nil if it is behind
-- the camera. The matrices have 16 floats like D3DMATRIX, see idlemod.transforms().
function motion.project(view, projection, x, y, z)
    local cx = x * view[0] + y * view[4] + z * view[8] + view[12]
    local cy = x * view[1] + y * view[5] + z * view[9] + view[13]
    local cz = x * view[2] + y * view[6] + z * view[10] + view[14]
    local sx = cx * projection[0] + cy * projection[4] + cz * projection[8] + projection[12]
    local sy = cx * projection[1] + cy * projection[5] + cz * projection[9] + projection[13]
    local sw = cx * projection[3] + cy * projection[7] + cz * projection[11] + projection[15]
    if sw <= 0 then return end
    local width, height = idlemod.screen()
    return (sx / sw + 1) / 2 * width, (1 - sy / sw) / 2 * height, math.sqrt(cx * cx + cy * cy + cz * cz)
end

-- Turns the nine numbers of a rotation matrix, row by row, into a quaternion x, y, z, w. to_matrix is the way back.
function motion.to_quaternion(a, b, c, d, e, f, g, h, i)
    local x, y, z, w
    if a + e + i > 0 then
        local s = 2 * math.sqrt(1 + a + e + i)
        x, y, z, w = (f - h) / s, (g - c) / s, (b - d) / s, s / 4
    elseif a > e and a > i then
        local s = 2 * math.sqrt(1 + a - e - i)
        x, y, z, w = s / 4, (b + d) / s, (g + c) / s, (f - h) / s
    elseif e > i then
        local s = 2 * math.sqrt(1 + e - a - i)
        x, y, z, w = (b + d) / s, s / 4, (f + h) / s, (g - c) / s
    else
        local s = 2 * math.sqrt(1 + i - a - e)
        x, y, z, w = (g + c) / s, (f + h) / s, s / 4, (b - d) / s
    end
    return x, y, z, w
end

function motion.to_matrix(x, y, z, w)
    return 1 - 2 * (y * y + z * z), 2 * (x * y + z * w), 2 * (x * z - y * w),
           2 * (x * y - z * w), 1 - 2 * (x * x + z * z), 2 * (y * z + x * w),
           2 * (x * z + y * w), 2 * (y * z - x * w), 1 - 2 * (x * x + y * y)
end

return motion

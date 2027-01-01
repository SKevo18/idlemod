-- Rotations and the way from the world into the picture. A quaternion is four numbers x, y, z, w, and a rotation matrix
-- is nine numbers, row by row.

local geometry = {}

-- The rotation a after the rotation b.
function geometry.multiply(ax, ay, az, aw, bx, by, bz, bw)
    return aw * bx + ax * bw + ay * bz - az * by, aw * by - ax * bz + ay * bw + az * bx,
           aw * bz + ax * by - ay * bx + az * bw, aw * bw - ax * bx - ay * by - az * bz
end

-- Turns a vector.
function geometry.rotate(qx, qy, qz, qw, x, y, z)
    local tx, ty, tz = 2 * (qy * z - qz * y), 2 * (qz * x - qx * z), 2 * (qx * y - qy * x)
    return x + qw * tx + qy * tz - qz * ty, y + qw * ty + qz * tx - qx * tz, z + qw * tz + qx * ty - qy * tx
end

-- Where a point of the world is in the picture: x, y in pixels and the distance from the camera, or nil if it is behind
-- the camera. The matrices have 16 floats like D3DMATRIX, see restomod.transforms().
function geometry.project(view, projection, x, y, z)
    local cx = x * view[0] + y * view[4] + z * view[8] + view[12]
    local cy = x * view[1] + y * view[5] + z * view[9] + view[13]
    local cz = x * view[2] + y * view[6] + z * view[10] + view[14]
    local sx = cx * projection[0] + cy * projection[4] + cz * projection[8] + projection[12]
    local sy = cx * projection[1] + cy * projection[5] + cz * projection[9] + projection[13]
    local sw = cx * projection[3] + cy * projection[7] + cz * projection[11] + projection[15]
    if sw <= 0 then return end
    local width, height = restomod.screen()
    return (sx / sw + 1) / 2 * width, (1 - sy / sw) / 2 * height, math.sqrt(cx * cx + cy * cy + cz * cz)
end

-- From a matrix to a quaternion. to_matrix is the way back.
function geometry.to_quaternion(a, b, c, d, e, f, g, h, i)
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

function geometry.to_matrix(x, y, z, w)
    return 1 - 2 * (y * y + z * z), 2 * (x * y + z * w), 2 * (x * z - y * w),
           2 * (x * y - z * w), 1 - 2 * (x * x + z * z), 2 * (y * z + x * w),
           2 * (x * z + y * w), 2 * (y * z - x * w), 1 - 2 * (x * x + y * y)
end

return geometry

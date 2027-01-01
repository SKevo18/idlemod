-- Helpers for the fields that karts and drops have for their items.

local ffi = require "ffi"

local AWAY = -100    -- the height of everything that is not in the world

local fields = {AWAY = AWAY, STEP = 0.01} -- the step is in seconds, because the game moves everything in steps

-- What a kart has without an item in the world.
function fields.away() return ffi.new("mhk3_vector", 0, AWAY, 0) end

function fields.distance(a, b)
    local x, y, z = a.x - b.x, a.y - b.y, a.z - b.z
    return math.sqrt(x * x + y * y + z * z)
end

function fields.swap(a, b, ...)
    for _, field in ipairs {...} do a[field], b[field] = b[field], a[field] end
end

function fields.swap_vectors(a, b)
    a.x, b.x = b.x, a.x
    a.y, b.y = b.y, a.y
    a.z, b.z = b.z, a.z
end

function fields.is_moving(direction) return direction.x ~= 0 or direction.y ~= 0 or direction.z ~= 0 end

return fields

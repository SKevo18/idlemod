-- Soap is three bubbles that leave the kart one after the other.

local ffi = require "ffi"
local mhk3 = restomod.game
local fields = require "mod.fields"
local away, distance, is_moving = fields.away, fields.distance, fields.is_moving
local swap, swap_vectors = fields.swap, fields.swap_vectors
local symbols = mhk3.symbols
local move_object, scale_object = restomod.func(symbols.move_object), restomod.func(symbols.scale_object)

local STEP = fields.STEP
local BUBBLE = "D:\\Moorhuhnkart/3dobjects_extras/bubble.lwo"
local BUBBLE_SIZE = ffi.new("mhk3_vector", 0.2, 0.2, 0.2)
local BUBBLE_TIME = 10
local soap = {
    item = mhk3.items.soap, count = settings.soaps, radius = 3, effect = "slip_time",
    models = {BUBBLE, BUBBLE, BUBBLE},
}
function soap.init(drop, objects)
    for i = 0, 2 do
        drop.soap_object[i] = objects[i + 1]
        scale_object(objects[i + 1], BUBBLE_SIZE)
    end
end
local function clear_bubble(drop, i)
    drop.soap_time[i].value, drop.soap_speed[i] = 0, 0
    drop.soap_direction[i] = ffi.new("mhk3_vector")
    drop.soap[i].at = away()
    move_object(drop.soap_object[i], drop.soap[i].at)
end
function soap.clear(drop)
    for i = 0, 2 do clear_bubble(drop, i) end
end
local function is_bubble(from, i) return from.soap_time[i].value ~= 0 and is_moving(from.soap_direction[i]) end
function soap.is_live(from) return is_bubble(from, 0) or is_bubble(from, 1) or is_bubble(from, 2) end
function soap.is_busy(kart)
    for i = 0, 2 do
        if kart.soap_time[i].value ~= 0 and not is_moving(kart.soap_direction[i]) then return true end
    end
end
function soap.swap(a, b)
    for i = 0, 2 do
        swap(a.soap_time[i], b.soap_time[i], "value")
        swap_vectors(a.soap[i].at, b.soap[i].at)
        swap(a.soap_object, b.soap_object, i)
        swap(a.soap_speed, b.soap_speed, i)
        swap_vectors(a.soap_direction[i], b.soap_direction[i])
    end
end
function soap.distance(from, kart)
    local nearest = math.huge
    for i = 0, 2 do
        if is_bubble(from, i) then nearest = math.min(nearest, distance(from.soap[i].at, kart.position)) end
    end
    return nearest
end
function soap.move(drop, race, steps)
    for i = 0, 2 do
        drop.soap_time[i].value = drop.soap_time[i].value + steps * STEP
        if not is_bubble(drop, i) or drop.soap_time[i].value > BUBBLE_TIME then
            clear_bubble(drop, i)
        else
            local at, direction = drop.soap[i].at, drop.soap_direction[i]
            for _ = 1, steps do
                local way = drop.soap_speed[i] * STEP
                at.x, at.y, at.z = at.x + direction.x * way, at.y + direction.y * way, at.z + direction.z * way
                drop.soap_speed[i] = math.max(drop.soap_speed[i] - 0.3, 0)
            end
            local y = at.y + 0.1 * math.sin(3 * race.time + 0.1 * (i + 1))
            move_object(drop.soap_object[i], mhk3.vector_of(at.x, y, at.z))
        end
    end
end

return soap

-- Rockets, which follow the path of their owner until a kart is near.

local ffi = require "ffi"
local mhk3 = restomod.game
local fields = require "mod.fields"
local away, distance, swap, swap_vectors = fields.away, fields.distance, fields.swap, fields.swap_vectors
local symbols = mhk3.symbols
local move_object, turn_object = restomod.func(symbols.move_object), restomod.func(symbols.turn_object)
local scale_object = restomod.func(symbols.scale_object)
local angle_of, section_at = restomod.func(symbols.angle_of), restomod.func(symbols.section_at)

local STEP = fields.STEP
local SPEED = 40

local ROCKET_SIZE = ffi.new("mhk3_vector", 2, 2, 2)
local rocket = {
    item = mhk3.items.homing_rocket, count = settings.rockets, radius = 3, effect = "rocket_time",
    models = {"D:\\Moorhuhnkart/3dobjects_extras/rakete_2.lwo"},
}
function rocket.init(drop, objects)
    drop.rocket_object = objects[1]
    scale_object(objects[1], ROCKET_SIZE)
end
function rocket.clear(drop)
    drop.rocket_flies, drop.rocket_active = 0, 0
    drop.rocket_target, drop.rocket_prey = -1, -1
    drop.rocket = away()
    move_object(drop.rocket_object, drop.rocket)
end
function rocket.is_live(from) return from.rocket_flies ~= 0 end
function rocket.is_busy() return false end
function rocket.swap(a, b)
    swap_vectors(a.rocket, b.rocket)
    swap_vectors(a.rocket_direction, b.rocket_direction)
    swap(a, b, "rocket_object", "rocket_flies", "rocket_active", "rocket_target", "rocket_path", "rocket_prey",
         "rocket_points")
end
-- A rocket goes through all karts but its target.
function rocket.distance(from, kart)
    if from.rocket_flies == 0 or from.rocket_target ~= kart.number then return math.huge end
    return distance(from.rocket, kart.position)
end
local function aim(drop, target)
    local at, direction = drop.rocket, drop.rocket_direction
    local length = distance(target, at)
    if length == 0 then return end
    direction.x, direction.y, direction.z =
        (target.x - at.x) / length, (target.y - at.y) / length, (target.z - at.z) / length
end
-- The same way that the game goes: along the path until the first kart is less than 9 sections behind, then 16 more
-- points of the path, and then straight to that kart.
local function steer(drop, race)
    if drop.rocket_target == -1 then
        local owner = race.karts[drop.number]
        if distance(owner.path[drop.rocket_path], drop.rocket) < 2 then
            drop.rocket_path = (drop.rocket_path + 1) % tonumber(owner.path_end - owner.path)
            aim(drop, owner.path[drop.rocket_path])
            if drop.rocket_prey ~= -1 then
                drop.rocket_points = drop.rocket_points + 1
                if drop.rocket_points > 15 then drop.rocket_target = drop.rocket_prey end
            end
        end
        if drop.rocket_prey == -1 then
            local section = section_at(race.map, drop.rocket)
            for i = 0, race.kart_count - 1 do
                local kart = race.karts[i]
                if kart.rank == 0 and bit.band(kart.section - section + 8, 0xFF) < 9 then
                    drop.rocket_prey, drop.rocket_points = i, 0
                    break
                end
            end
        end
    end
    if drop.rocket_target ~= -1 then aim(drop, race.karts[drop.rocket_target].position) end
end
function rocket.move(drop, race, steps)
    local at, direction = drop.rocket, drop.rocket_direction
    for _ = 1, steps do
        steer(drop, race)
        at.x, at.y, at.z =
            at.x + direction.x * SPEED * STEP, at.y + direction.y * SPEED * STEP, at.z + direction.z * SPEED * STEP
    end
    move_object(drop.rocket_object, at)
    turn_object(drop.rocket_object, mhk3.vector_of(0, angle_of(direction), 0), 0)
end

return rocket

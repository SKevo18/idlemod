-- A kart has one place for each kind of item that stays in the world. This mod moves what is there into a drop before
-- the kart uses the same item again. Drops only lie around or fly. When one comes near a kart that it could hit, it
-- changes places with the item in the kart of its owner, and the game does the rest.
local ffi = require "ffi"
local mhk3 = idlemod.game
local symbols = mhk3.symbols
local move_object, turn_object = idlemod.func(symbols.move_object), idlemod.func(symbols.turn_object)
local scale_object = idlemod.func(symbols.scale_object)
local angle_of, section_at = idlemod.func(symbols.angle_of), idlemod.func(symbols.section_at)

local AWAY = -100    -- the height of everything that is not in the world
local STEP = 0.01    -- seconds, the game moves everything in steps
local MAX_STEPS = 20 -- for each picture, like the game
local SPEED = 40     -- of rockets, and of bubbles when they leave the kart
local MARGIN = 2     -- a drop changes places this much before it hits
local NETWORK = 2

-- What a kart has without an item in the world.
local function away() return ffi.new("mhk3_vector", 0, AWAY, 0) end

local vector = ffi.new("mhk3_vector")
local function place(object, x, y, z)
    vector.x, vector.y, vector.z = x, y, z
    move_object(object, vector)
end

local function distance(a, b)
    local x, y, z = a.x - b.x, a.y - b.y, a.z - b.z
    return math.sqrt(x * x + y * y + z * z)
end

local function swap(a, b, ...)
    for _, field in ipairs {...} do a[field], b[field] = b[field], a[field] end
end

local function swap_vectors(a, b)
    a.x, b.x = b.x, a.x
    a.y, b.y = b.y, a.y
    a.z, b.z = b.z, a.z
end

local function is_moving(direction) return direction.x ~= 0 or direction.y ~= 0 or direction.z ~= 0 end

-- In all functions `from` is a kart or a drop, which has the same fields.
local mine = {
    item = mhk3.items.mine, count = 24, radius = 1.6, effect = "mine_time",
    models = {"D:\\Moorhuhnkart/3dobjects_extras/miene_02.lwo"},
}
function mine.init(drop, objects) drop.mine_object = objects[1] end
function mine.clear(drop)
    drop.mine = away()
    move_object(drop.mine_object, drop.mine)
end
function mine.is_live(from) return from.mine.y ~= AWAY end
function mine.is_busy(kart) return kart.mine_delay ~= -1 end
function mine.swap(a, b)
    swap_vectors(a.mine, b.mine)
    swap(a, b, "mine_object")
end
function mine.distance(from, kart) return distance(from.mine, kart.position) end

local magnet = {
    item = mhk3.items.magnet, count = 12, radius = 5, effect = "held_time",
    models = {"D:\\Moorhuhnkart/3dobjects_extras/magnet.lwo"},
}
function magnet.init(drop, objects) drop.magnet_object = objects[1] end
function magnet.clear(drop)
    drop.magnet = away()
    move_object(drop.magnet_object, drop.magnet)
end
function magnet.is_live(from) return from.magnet.y ~= AWAY end
-- A magnet that holds a kart has to stay with its owner, because that is where the game looks for it.
function magnet.holds(kart, race)
    for i = 0, race.kart_count - 1 do
        if race.karts[i].magnet_owner == kart.number then return true end
    end
end
function magnet.is_busy(kart, race) return kart.magnet_delay ~= -1 or magnet.holds(kart, race) end
function magnet.swap(a, b)
    swap_vectors(a.magnet, b.magnet)
    swap(a, b, "magnet_object")
end
function magnet.distance(from, kart) return distance(from.magnet, kart.position) end

-- Soap is three bubbles that leave the kart one after the other.
local BUBBLE = "D:\\Moorhuhnkart/3dobjects_extras/bubble.lwo"
local BUBBLE_SIZE = ffi.new("mhk3_vector", 0.2, 0.2, 0.2)
local BUBBLE_TIME = 10
local soap = {item = mhk3.items.soap, count = 6, radius = 3, effect = "slip_time", models = {BUBBLE, BUBBLE, BUBBLE}}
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
            place(drop.soap_object[i], at.x, at.y + 0.1 * math.sin(3 * race.time + 0.1 * (i + 1)), at.z)
        end
    end
end

local ROCKET_SIZE = ffi.new("mhk3_vector", 2, 2, 2)
local rocket = {
    item = mhk3.items.homing_rocket, count = 12, radius = 3, effect = "rocket_time",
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
    vector.x, vector.y, vector.z = 0, angle_of(direction), 0
    turn_object(drop.rocket_object, vector, 0)
end

local kinds = {mine, magnet, soap, rocket}
for _, kind in ipairs(kinds) do kind.drops, kind.free = {}, {} end
rocket.drops = mhk3.extra_rockets

-- The models have to be in the scene before the race starts. The game finds the objects of a kart by counting, so the
-- additional ones come after those of all karts. The shadow is the last object of a kart.
local scene, shadows = nil, 0
idlemod.hook(symbols.add_object, function(original, this, device, model, layer)
    local object = original(this, device, model, layer)
    if not ffi.string(model):find("kart_shadow", 1, true) then return object end
    shadows = shadows + 1
    local race = mhk3.last_race[0]
    if shadows < race.kart_count then return object end

    scene, shadows = this, 0
    for _, kind in ipairs(kinds) do
        while kind.drops[1] do table.remove(kind.drops) end
        kind.free = {}
        for _ = 1, race.settings.connection == NETWORK and 0 or kind.count do
            local drop, objects = ffi.new("mhk3_kart"), {}
            for i, file in ipairs(kind.models) do objects[i] = original(this, device, file, 0) end
            kind.init(drop, objects)
            kind.clear(drop)
            table.insert(kind.free, drop)
        end
    end
    return object
end)

local function running_race()
    local race = mhk3.race()
    if race and race.scene == scene then return race end
end

idlemod.hook(symbols.use_item, function(original, kart, time, seconds)
    local race = running_race()
    for _, kind in ipairs(race and kinds or {}) do
        if kind.item == kart.item and kind.is_live(kart) and not (kind.holds and kind.holds(kart, race)) then
            local drop = table.remove(kind.free) or table.remove(kind.drops, 1)
            if drop then
                kind.clear(drop)
                drop.number = kart.number
                kind.swap(kart, drop)
                table.insert(kind.drops, drop)
            end
        end
    end
    original(kart, time, seconds)
end)

-- The game skips a hit while another kart still suffers from a mine of the same driver.
idlemod.patch(0x4A9380, "0F 84 72 04 00 00", "0F 1F 44 00 00 90")
-- A second after a hit, the game removes the rocket of the driver who fired again. By then it can be a new one.
idlemod.patch(0x5014D6, "0F 8C E8 00 00 00", "E9 E9 00 00 00 90")

-- The distance to the nearest kart that the item can hit.
local function reach(kind, race, owner, from)
    local nearest = math.huge
    for i = 0, race.kart_count - 1 do
        local kart = race.karts[i]
        local can_hit = kart.fall_time == 0 and kart[kind.effect] == 0
        if kind ~= rocket then
            can_hit = can_hit and i ~= owner.number and kart.shield_time == 0 and kart.can_drive ~= 0
        end
        if can_hit then nearest = math.min(nearest, kind.distance(from, kart)) end
    end
    return nearest
end

local last_time = 0
idlemod.on_frame(function()
    local race = running_race()
    if not race then
        last_time = 0
        return
    end
    local steps = math.min(math.floor((race.time - last_time) / STEP + 0.5), MAX_STEPS)
    last_time = race.time

    for _, kind in ipairs(kinds) do
        for i = #kind.drops, 1, -1 do
            local drop = kind.drops[i]
            local owner = race.karts[drop.number]
            if kind.move then kind.move(drop, race, steps) end
            local near = reach(kind, race, owner, drop)
            if near < kind.radius + MARGIN and not kind.is_busy(owner, race)
                    and near < reach(kind, race, owner, owner) then
                kind.swap(owner, drop)
            end
            if not kind.is_live(drop) then
                kind.clear(drop)
                table.insert(kind.free, table.remove(kind.drops, i))
            end
        end
    end
end)

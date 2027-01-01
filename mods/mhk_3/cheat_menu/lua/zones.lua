-- What the zones of a track do to the karts of the players.

local ffi = require "ffi"
local mhk3, menu = restomod.game, restomod.menu

-- The zones of a track are meshes. The game calls a function for each contact of a kart with one, and these change it
-- for the karts of the players. Opponents keep the zones, because they need them to get free again.
local zone_states = {"off", "ignore", "solid"}
local reset_zones = menu.mode("reset_zones", "Zones that set you back: normal, not there, wall", zone_states)
local fall_zones = menu.mode("fall_zones", "Gaps you fall into: normal, solid ground, wall", zone_states)

local WHEEL, KART = 5, 6
local touch_wall = restomod.func(mhk3.symbols.touch_wall)

local function part_of(contact, kind)
    local a, b = contact.a.data, contact.b.data
    return a.kind == kind and a.number or b.number
end

restomod.hook(mhk3.symbols.touch_reset, function(original, this, surface, contact)
    local race, number = mhk3.race(), part_of(contact, KART)
    if reset_zones.state == "off" or not race or not mhk3.is_player(race, number) then
        return original(this, surface, contact)
    end
    if reset_zones.state == "ignore" then
        surface.is_solid = 0
        return surface
    end
    touch_wall(this, surface, contact)
    -- The normal of a wall has to point at the kart, and a reset zone can face the other way.
    local at, wall, normal = race.karts[number].position, race.karts[number].wall, race.karts[number].wall_normal
    if (at.x - wall.x) * normal.x + (at.y - wall.y) * normal.y + (at.z - wall.z) * normal.z < 0 then
        normal.x, normal.y, normal.z = -normal.x, -normal.y, -normal.z
    end
    return surface
end)

-- A fall zone is a floor in the gap, and a kart falls when it has all wheels over it. Some lie at the height of the
-- road, others up to 6 below it. For each player: the last place on the road, and the wheels that touch a zone now.
local edges = {}
local NOTHING = -100

-- Gives the kart a contact with a wall that keeps it out of the gap.
local function block(kart, edge, contact, wheel, time)
    if edge.time ~= time then edge.time, edge.wheels, edge.count, edge.x, edge.z = time, {}, 0, 0, 0 end
    if edge.wheels[wheel] then return end
    edge.wheels[wheel], edge.count = true, edge.count + 1
    -- The wall faces away from the wheels that are over the gap.
    edge.x, edge.z = edge.x + kart.position.x - contact.x, edge.z + kart.position.z - contact.z
    if edge.count < 2 then return end

    local length = math.sqrt(edge.x ^ 2 + edge.z ^ 2)
    local way = kart.is_reversing ~= 0 and -1 or 1
    local x, z = kart.direction.x * way, kart.direction.z * way
    local wall, normal = kart.wall, kart.wall_normal
    if length < 0.1 or kart.position.y < edge.road.y - 0.5 then
        -- It is already in the gap. After a frontal crash the game puts a kart back to the place before it.
        kart.before = edge.road
        kart.fall_speed = 0
        normal.x, normal.y, normal.z = -x, 0, -z
    else
        normal.x, normal.y, normal.z = edge.x / length, 0, edge.z / length
        if normal.x * x + normal.z * z > 0 then return end -- on its way out
        -- The game puts a kart next to the point of the contact. This point leads to a place one step from the gap.
        local away = math.max(kart.speed, 0.05) - kart.body.scale * 0.601
        wall.x, wall.z = kart.position.x + normal.x * away, kart.position.z + normal.z * away
        wall.y = kart.position.y + 0.1
    end
    kart.wall_depth = 0.1
end

restomod.hook(mhk3.symbols.touch_fall, function(original, this, surface, contact)
    local race, part = mhk3.race(), part_of(contact, WHEEL)
    local number, wheel = math.floor(part / 5), part % 5
    if fall_zones.state == "off" or not race or not mhk3.is_player(race, number)
            or race.karts[number].fall_time ~= 0 then
        return original(this, surface, contact)
    end
    local kart, edge = race.karts[number], edges[number]
    local road = kart.ground[wheel]
    original(this, surface, contact)
    kart.over_fall[wheel] = 0
    if road ~= NOTHING then
        kart.ground[wheel] = road -- the zone goes on below the road
    elseif fall_zones.state == "solid" and edge then
        block(kart, edge, contact, wheel, race.time)
        kart.ground[wheel] = edge.road.y
    end
    return surface
end)

-- Has to run for each picture.
local function remember_road()
    local race = mhk3.race()
    if not race then
        edges = {}
        return
    end
    for number = 0, race.kart_count - 1 do
        local kart, edge = race.karts[number], edges[number]
        local near_gap = edge and edge.time and race.time - edge.time < 0.05
        if mhk3.is_player(race, number) and kart.is_airborne == 0 and kart.fall_time == 0 and not near_gap then
            edges[number] = {road = ffi.new("mhk3_vector", kart.position)}
        end
    end
end

return {remember_road = remember_road}

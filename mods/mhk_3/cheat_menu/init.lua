local ffi = require "ffi"
local mhk3, menu = idlemod.game, idlemod.menu
local scale = require("games.scale")()

local ITEMS = {"turbo", "shield", "homing_rocket", "mine", "magnet", "shrinker", "froster", "weight", "soap"}
local ENDLESS_SHIELD = 1000 -- seconds, a normal shield has 9.5

local function player()
    local kart = mhk3.player()
    if not kart then menu.print("this works only in a race") end
    return kart
end

local infinite_items = menu.toggle("infinite_items", "Your items are never used up")
menu.choice("item", "Give yourself an item", ITEMS, function(name)
    local kart = player()
    if kart then mhk3.set_item(kart, mhk3.items[name]) end
end)
local invincible = menu.toggle("invincible", "Items of the others do not hurt you", function(on)
    local kart = mhk3.player()
    if not on and kart and kart.shield_time > 10 then kart.shield_time = 0.01 end
end)
local speed = menu.number("speed", "Speed of your kart", {min = 0.5, max = 2, step = 0.25, value = 1})
local rivals = menu.number("rivals", "Speed of the other karts", {min = 0.25, max = 2, step = 0.25, value = 1})
menu.action("last_lap", "Make this lap your last one", function()
    local kart = player()
    if not kart then return end
    local settings = mhk3.race().settings
    -- The laps that are left out count 0 seconds, which would be a record in a time trial.
    if settings.mode == 0 then return menu.print("not in a time trial") end
    if settings.mode == 2 then return menu.print("this race has no number of laps") end
    if kart.lap < 0 then return menu.print("cross the start line first") end
    kart.lap = math.max(kart.lap, settings.laps - 1)
end)

-- The zones of a track are meshes. The game calls a function for each contact of a kart with one, and these change it
-- for the karts of the players. Opponents keep the zones, because they need them to get free again.
local zone_states = {"off", "ignore", "solid"}
local reset_zones = menu.mode("reset_zones", "Zones that set you back: normal, not there, wall", zone_states)
local fall_zones = menu.mode("fall_zones", "Gaps you fall into: normal, solid ground, wall", zone_states)

local WHEEL, KART = 5, 6
local touch_wall = idlemod.func(mhk3.symbols.touch_wall)

local function part_of(contact, kind)
    local a, b = contact.a.data, contact.b.data
    return a.kind == kind and a.number or b.number
end

idlemod.hook(mhk3.symbols.touch_reset, function(original, this, surface, contact)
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

idlemod.hook(mhk3.symbols.touch_fall, function(original, this, surface, contact)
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

local function scale_kart(kart, factor)
    for _, field in ipairs {"max_speed", "turbo_speed", "acceleration"} do
        scale(kart.number .. field, kart.parameters, field, factor)
    end
end

local last_item
idlemod.on_frame(function()
    remember_road()
    local kart = mhk3.player()
    if not kart then
        last_item = nil
        return
    end

    if kart.item ~= mhk3.items.none then
        last_item = kart.item
    elseif infinite_items.on and last_item and kart.finished == 0 then
        mhk3.set_item(kart, last_item)
    end

    -- Only the time of the shield, so there is no bubble. A shield from a box runs out as usual, and then this one
    -- begins again.
    if invincible.on and kart.shield_time == 0 then kart.shield_time = ENDLESS_SHIELD end

    scale_kart(kart, speed.value)
    for _, rival in ipairs(mhk3.rivals()) do scale_kart(rival, rivals.value) end
end)

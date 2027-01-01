-- Items of an online race. Each player decides what hits the own kart.

local ffi = require "ffi"
local our = require "mod.session"
local mhk4 = restomod.game
local symbols, kinds = mhk4.symbols, mhk4.items

-- Items that become a thing on the track. The value is true if they belong to one driver.
local PROJECTILES = {
    [kinds.oil] = false, [kinds.rocket] = false, [kinds.fake_box] = false, [kinds.freeze] = false,
    [kinds.bananas] = true, [kinds.pumpkin] = true, [kinds.mole_hole] = true,
}
local PROJECTILE_SURFACE = 30
local NO_SOUND = 0xFFFF
-- How close a kart must be for the electric ray and the turtle shell of another one, as in the game.
local RAY_RANGE, RAM_RANGE = 9, 2.5

local hit_kart = restomod.func(symbols.hit_kart)
local add_projectile = restomod.func(symbols.add_projectile)

local items = {}

local function distance(a, b)
    return math.sqrt((a.x - b.x) ^ 2 + (a.y - b.y) ^ 2 + (a.z - b.z) ^ 2)
end

-- Something that another player did with an item. The values can be anything.
function items.receive(race, slot, kind, values)
    local game_race = our.race()
    local puppet = game_race and our.session.puppets[slot]
    if not puppet or race.slots[slot].left then return end
    local kart, player = game_race.karts[slot - 1], mhk4.player()

    if kind == "ray" then
        if kart.special_item == kinds.electric_ray and distance(kart, player) < RAY_RANGE then
            hit_kart(player, kinds.electric_ray, slot - 1, 0, 1)
        end
    elseif kind == "shot" then
        local is_special = PROJECTILES[values.item]
        if is_special == nil or is_special and values.item ~= kart.special_item then return end
        local at, direction = ffi.new("float[3]"), ffi.new("float[3]")
        for i, key in ipairs {"x", "y", "z"} do
            local part = values["d" .. key]
            if type(values[key]) ~= "number" or type(part) ~= "number" then return end
            at[i - 1], direction[i - 1] = values[key], part
        end
        local length = math.sqrt(direction[0] ^ 2 + direction[1] ^ 2 + direction[2] ^ 2)
        -- Each of them is a thing for the physics, so nobody may fill the track with them.
        local is_near = (at[0] - kart.x) ^ 2 + (at[1] - kart.y) ^ 2 + (at[2] - kart.z) ^ 2 < 30 ^ 2
        if not is_near or not (length > 0.5 and length < 1.5) or puppet.shots >= 20 then return end
        puppet.shots = puppet.shots + 1
        add_projectile(game_race.projectiles, values.item, at, direction, slot - 1)
    end
end

-- The turtle shell of another kart hurts the player if it is close enough.
function items.ram(kart, slot)
    local player = mhk4.player()
    if kart.special_item == kinds.turtle_shell and distance(kart, player) < RAM_RANGE then
        hit_kart(player, kinds.turtle_shell, slot - 1, 0, 1)
    end
end

restomod.hook(symbols.use_item, function(original, kart)
    if our.race() and kart.number == our.session.player and kart.item == kinds.electric_ray and kart.finished == 0 then
        our.session.race:send("ray", {})
    end
    original(kart)
end)

-- A crash of the own game would also end the race for the others.
restomod.hook(symbols.play_sound, function(original, program, sound)
    if our.race() and sound == NO_SOUND then return nil end
    return original(program, sound)
end)

restomod.hook(symbols.add_projectile, function(original, list, item, at, direction, owner)
    original(list, item, at, direction, owner)
    if our.race() and owner == our.session.player then
        our.session.race:send("shot", {item = item, x = at[0], y = at[1], z = at[2],
                                       dx = direction[0], dy = direction[1], dz = direction[2]})
    end
end)

-- In the LAN mode the computer of the attacker decides what was hit. Here each player decides it for the own kart.
restomod.hook(symbols.touch_projectile, function(original, settings, joint, contact)
    if our.race() then
        local is_first = contact.a.object.surface == PROJECTILE_SURFACE
        local geom, other = is_first and contact.a or contact.b, is_first and contact.b or contact.a
        local projectile, kart = geom.object.projectile, other.object.kart
        local is_solid = bit.band(geom.flags, 16) ~= 0
        if is_solid and kart.number == our.session.player and projectile.owner ~= our.session.player then
            hit_kart(kart, projectile.item, projectile.owner, 0, 1)
        end
    end
    return original(settings, joint, contact)
end)

return items

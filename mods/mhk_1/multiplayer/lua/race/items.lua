-- Items and hits. The owner of a kart decides what it uses and what hits it, and the others repeat that.

local ffi = require "ffi"
local session = require "mod.session"
local karts = require "mod.race.kart"
local game = restomod.game
local call = game.functions
local is_own, puppet_of = session.is_own, session.puppet_of
local count, held_item, has_effect, place_of = karts.count, karts.held_item, karts.has_effect, karts.place_of
local pick_up = ffi.cast(game.symbols.pick_up[2], game.symbols.pick_up[1])

-- Sections of PowerUp.ini that traps and shots put on a kart. The first four lie on the road before.
local EFFECTS = {"effect:kaugummi", "effect:wurfloch", "effect:nagelbrett", "effect:wasserbombe",
                 "effect:feuerkugel", "effect:rakete-explode"}
local TRAPS = 4
local effect_numbers = {}
for i, effect in ipairs(EFFECTS) do effect_numbers[effect] = i end

local TRAP_RADIUS = 90          -- a trap that hit somebody is not further away
local FARTHEST = 20000          -- no track has a place with a larger number
local REPEATED_HIT = 3          -- seconds in which news of a hit means the one that this game already shows

local granting = false          -- this script gives something to a puppet, and not the simulation
local picking_up = false

local items = {}

-- Items go to the others when the kart uses them.
restomod.hook(game.symbols.functions.use_item, function(original, kart, text)
    if not session.race or not is_own(kart) then return original(kart, text) end
    local item, number = held_item(kart), count(kart.picked)
    original(kart, text)
    if item > 0 and count(kart.picked) < number then session.race:send("use", {item = item}) end
end)

-- Gives a puppet what the owner holds.
function items.hold(puppet, kart, item, now)
    if held_item(kart) == item or now - (puppet.used or -1) < 0.5 then return end
    if item == 0 then return call.drop_items(kart) end
    granting = true
    game.give(kart, game.items[item])
    granting = false
end

-- Shots create their effect directly, and traps with pick_up. A trap has no effect on a kart with a shield.
restomod.hook(game.symbols.functions.create_powerup, function(original, name, kart)
    local powerup = original(name, kart)
    local effect = session.race and effect_numbers[game.text(name)]
    if effect then
        local puppet = puppet_of(kart)
        if puppet then
            puppet.hits[effect] = game.application().time
        elseif not picking_up and is_own(kart) then
            session.race:send("hit", {effect = effect})
        end
    end
    return powerup
end)

restomod.hook(game.symbols.pick_up, function(original, kart, name)
    if not session.race then return original(kart, name) end
    kart = ffi.cast("mhk_kart *", kart)
    local text = game.text(name)
    local box = text:find("^pickup:") ~= nil
    if box and not granting and (puppet_of(kart) or session.finish_time and is_own(kart)) then return nil end
    picking_up = true
    local powerup = original(kart, name)
    picking_up = false
    if powerup ~= nil and effect_numbers[text] and is_own(kart) then
        session.race:send("hit", {effect = effect_numbers[text]})
    end
    return powerup
end)

-- A water bomb lands in the middle of a piece of the road, and a small difference at the start can mean another piece.
-- So the game of the thrower decides. Its news can come before the flight begins here or during it.
local function use_landing(throw)
    local puppet = session.race and puppet_of(throw.kart)
    local landing = puppet and puppet.landing
    if not landing then return end
    puppet.landing = nil
    local dx, dy = landing.x - throw.start.x, landing.y - throw.start.y
    local distance = math.max(math.sqrt(dx * dx + dy * dy), 1)
    throw.landing.x, throw.landing.y = landing.x, landing.y
    throw.direction_x, throw.direction_y = dx / distance, dy / distance
end

restomod.hook(game.symbols.functions.start_throw, function(original, throw)
    local result = original(throw)
    if session.race and is_own(throw.kart) then
        session.race:send("throw", {x = throw.landing.x, y = throw.landing.y})
    end
    use_landing(throw)
    return result
end)

restomod.hook(game.symbols.functions.end_throw, function(original, throw)
    use_landing(throw)
    original(throw)
end)

-- A number of an event that can be a part of a place. NaN is in no range.
local function is_coordinate(value) return type(value) == "number" and value >= -FARTHEST and value <= FARTHEST end

-- A number of an event that can be a position in a list.
local function entry(list, position) return type(position) == "number" and list[position] or nil end

local function remove_trap(track, kart, name)
    local x, y = place_of(kart)
    local nearest, nearest_distance
    local node = track.pickups.next
    while node ~= track.pickups do
        local trap = ffi.cast("mhk_pickup *", node.object)
        if game.text(trap.powerup) == name then
            local tx, ty = place_of(trap)
            local distance = math.sqrt((tx - x) ^ 2 + (ty - y) ^ 2)
            if distance < (nearest_distance or TRAP_RADIUS) then nearest, nearest_distance = trap, distance end
        end
        node = node.next
    end
    if not nearest then return end
    call.remove_pickup(track, nearest)
    call.remove_object(track, nearest)
    local delete = ffi.cast("void (__thiscall ***)(void *, int)", nearest)[0][0]
    delete(nearest, 1)
end

function items.receive(_, slot, kind, event)
    local puppet, track = session.puppets[-slot], game.track()
    if not puppet or not puppet.known or puppet.gone or not track or track.state < 4 then return end
    local kart, now = puppet.kart, game.application().time
    if kind == "use" then
        local item = entry(game.items, event.item)
        if not item or kart.hidden > 0 then return end
        puppet.used = now
        granting = true
        if held_item(kart) ~= event.item then game.give(kart, item) end
        call.use_item(kart, "")
        granting = false
    elseif kind == "throw" then
        if is_coordinate(event.x) and is_coordinate(event.y) then puppet.landing = {x = event.x, y = event.y} end
    elseif kind == "hit" then
        local name = entry(EFFECTS, event.effect)
        if not name or has_effect(kart, name) then return end
        if now - (puppet.hits[event.effect] or -100) < REPEATED_HIT then return end
        if event.effect <= TRAPS then remove_trap(track, kart, name) end
        -- The owner already knows that nothing protected the kart.
        local driving_time, invincible = kart.driving_time, kart.invincible
        kart.driving_time, kart.invincible = 1000, 0
        pick_up(kart, game.to_name(name))
        kart.driving_time, kart.invincible = driving_time, kart.invincible + invincible
    end
end

return items

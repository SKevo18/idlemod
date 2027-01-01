-- Items and hits between the players. An item starts in every game where its owner used it, and only the game of the
-- player who gets hit decides about the hit.
local ffi = require "ffi"
local our = require "mod.session"
local mhk2 = restomod.game
local symbols = mhk2.symbols

local HITS = {"fake powerup", "homing missile powerup", "glibber ball powerup", "x-field powerup", "black hole powerup"}
local SET_BACK = mhk2.animations.set_back

local send_message = restomod.func(symbols.car_message)

local items = {}

-- These run for some seconds. They are a part of the state that a player sends, and not a message.
items.RUNNING = {[mhk2.items.siren] = true, [mhk2.items.shield] = true, [mhk2.items.turbo] = true}

-- The kinds of hits by the number of their message in the game.
function items.hit_kinds()
    local kinds = {}
    for kind, name in ipairs(HITS) do kinds[mhk2.message(name)] = kind end
    return kinds
end

mhk2.on_powerup_used(function(car, item)
    local session = our.session
    if not session or car ~= session.own or items.RUNNING[item] then return end
    -- Beside the road, a rocket hits the kart that fires it.
    if item == mhk2.items.rocket and not car.on_road then return end
    session.race:send("item", {item = item, back = car.looks_back,
                               x = car.position[0], y = car.position[1], z = car.position[2],
                               a = car.rotation[0], b = car.rotation[1], c = car.rotation[2], d = car.rotation[3]})
end)

-- A kart of the others takes a box, but what is in it does not matter here.
restomod.hook(symbols.take_box, function(original, manager, message, number)
    if our.session and number > 0 then return 0 end
    return original(manager, message, number)
end)

-- Messages to a kart -------------------------------------------------------------------------------------------------

local function is_protected(car)
    return car.active_item == mhk2.items.siren or car.active_item == mhk2.items.shield or
        car.animation == SET_BACK
end

local showing = false -- while a hit of another player goes to the kart
restomod.hook(symbols.car_message, function(original, this, message, text)
    local session = our.session
    if not session or showing then return original(this, message, text) end
    local car = ffi.cast("mhk2_car *", this - 0x2C)
    local kind = session.hits[message]
    if our.puppet_of(car) then return kind and is_protected(car) and 1 or 0 end

    local is_hit = kind and not is_protected(car)
    local laps, best = car.laps, car.best_lap
    local result = original(this, message, text)
    if is_hit then session.race:send("hit", {kind = kind}) end
    -- The list of lap times starts at lap 0, and the best time is in front of it.
    if laps == -1 and car.laps == 0 and best > 0 then car.best_lap = math.min(best, car.best_lap) end
    return result
end)

local receive = {}

function receive.hit(car, values)
    local name = HITS[values.kind]
    if not name then return end
    mhk2.end_powerup(car)
    if car.animation == SET_BACK then car.animation = 0 end
    showing = true
    send_message(ffi.cast("uint8_t *", car) + 0x2C, mhk2.message(name), nil)
    showing = false
end

local function numbers(values, names)
    local list = {}
    for i, name in ipairs(names) do
        local value = values[name]
        if type(value) ~= "number" or not (math.abs(value) < 10000) then return end
        list[i] = value
    end
    return list
end

-- The item starts from the place where the owner used it.
function receive.item(car, values)
    local item = values.item
    if type(item) ~= "number" or not mhk2.item_names[item] or item < 0 or items.RUNNING[item] then return end
    local position, rotation = numbers(values, {"x", "y", "z"}), numbers(values, {"a", "b", "c", "d"})
    if not position or not rotation then return end
    local length = math.sqrt(rotation[1] ^ 2 + rotation[2] ^ 2 + rotation[3] ^ 2 + rotation[4] ^ 2)
    if not (length > 0.9 and length < 1.1) then return end

    local old = ffi.new("float[7]")
    ffi.copy(old, car.position, 28)
    for i = 0, 2 do car.position[i] = position[i + 1] end
    for i = 0, 3 do car.rotation[i] = rotation[i + 1] end
    car.looks_back, car.on_road = values.back == true, true
    -- The new item takes the place of the siren, the shield or the turbo, like for the owner.
    mhk2.use_powerup(car, item)
    car.looks_back = false
    ffi.copy(car.position, old, 28)
end

function items.receive(_, slot, kind, values)
    local session = our.session
    if not session.own or session.phase == "ready" then return end
    for _, puppet in pairs(session.puppets) do
        if puppet.slot == slot and not puppet.hidden and receive[kind] then receive[kind](puppet.car, values) end
    end
end

return items

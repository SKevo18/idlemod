-- The uses of items and the hits. Every computer only looks for hits on its own kart and tells the others, which show
-- them. The items of the others are used here once more with the function of the game.

local mhk3 = restomod.game
local items, set_item, use_item = mhk3.items, mhk3.set_item, mhk3.use_item
local driving = require "games.mhk_3.races.driving"
local races = require "games.mhk_3.races"
local effects = require "mod.race.effects"
local session = require "mod.session"
local things = require "mod.race.things"
local kart_of, slot_of = session.kart_of, session.slot_of

local messages = {}

local usable = {}
for name, item in pairs(items) do usable[item] = name ~= "none" end

function messages.receive(race, slot, kind, values)
    local kart = kart_of(slot)
    if session.current.game.start_state == races.WAITING or race.slots[slot].left then return end
    if kind == "use" and usable[values.item] then
        session.current.puppets[kart.number].last_use = session.current.game.time
        local shrunk = kart.shrunk_time
        kart.shrunk_time = 0 -- a kart that is small cannot use items
        set_item(kart, values.item)
        use_item(kart, session.current.game.time, driving.STEP)
        kart.shrunk_time = shrunk
    elseif kind == "hit" and effects.by_name[values.effect] then
        effects.by_name[values.effect].show(kart, race.slots[values.by] and kart_of(values.by))
        if things.shots[values.effect] then things.end_shot(values.effect, kart) end
    elseif kind == "rocket" and race.slots[values.by] then
        things.rocket.clear(kart_of(values.by))
        effects.explode(kart, kart.position)
        if values.crash then
            kart.rocket_time = 1
            effects.crash(kart)
        end
    end
end

-- The effects on the own kart before a picture, and the rockets that fly to it. messages.send compares them with the
-- ones after it.
function messages.look(game)
    local own, before, rockets = game.karts[0], {}, {}
    for name, effect in pairs(effects.by_name) do before[name] = own[effect.field] end
    for number = 0, game.kart_count - 1 do
        local kart = game.karts[number]
        if kart.rocket_flies ~= 0 and kart.rocket_target == 0 then rockets[number] = true end
    end
    return before, rockets
end

-- Tells the others what happened to the own kart in this picture.
function messages.send(kart, before, rockets)
    for name, effect in pairs(effects.by_name) do
        if before[name] == 0 and kart[effect.field] ~= 0 then
            local by = effect.owner and kart[effect.owner] or -1
            session.current.race:send("hit", {effect = name, by = by >= 0 and slot_of(by) or 0})
            if things.shots[name] then things.end_shot(name, kart) end
        end
    end
    for number in pairs(rockets) do
        if session.current.game.karts[number].rocket_flies == 0 and kart.rocket_owner == number then
            session.current.race:send("rocket", {by = slot_of(number), crash = kart.rocket_time ~= 0})
        end
    end
end

restomod.hook(mhk3.symbols.use_item, function(original, kart, time, seconds)
    local item = kart.item
    original(kart, time, seconds)
    local now = session.current
    if now and now.game and kart.number == 0 and item ~= items.none and kart.item == items.none then
        now.race:send("use", {item = item})
    end
end)

return messages

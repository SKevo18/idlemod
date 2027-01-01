-- A kart has one place for each kind of item that stays in the world. This mod moves what is there into a drop before
-- the kart uses the same item again. Drops only lie around or fly. When one comes near a kart that it could hit, it
-- changes places with the item in the kart of its owner, and the game does the rest.
local mhk3 = restomod.game
local fields = require "mod.fields"
local kinds = require "mod.items"
local running_race = require("mod.models").running_race

local STEP = fields.STEP
local MAX_STEPS = 20 -- for each picture, like the game
local MARGIN = 2     -- a drop changes places this much before it hits

restomod.hook(mhk3.symbols.use_item, function(original, kart, time, seconds)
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
restomod.patch(0x4A9380, "0F 84 72 04 00 00", "0F 1F 44 00 00 90")
-- A second after a hit, the game removes the rocket of the driver who fired again. By then it can be a new one.
restomod.patch(0x5014D6, "0F 8C E8 00 00 00", "E9 E9 00 00 00 90")

-- The distance to the nearest kart that the item can hit.
local function reach(kind, race, owner, from)
    local nearest = math.huge
    for i = 0, race.kart_count - 1 do
        local kart = race.karts[i]
        local can_hit = kart.fall_time == 0 and kart[kind.effect] == 0
        if kind ~= kinds.rocket then
            can_hit = can_hit and i ~= owner.number and kart.shield_time == 0 and kart.can_drive ~= 0
        end
        if can_hit then nearest = math.min(nearest, kind.distance(from, kart)) end
    end
    return nearest
end

local last_time = 0
restomod.on_frame(function()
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

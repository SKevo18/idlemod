-- Mines and magnets, which stay where a kart has put them.

local mhk3 = restomod.game
local fields = require "mod.fields"
local away, distance, swap, swap_vectors = fields.away, fields.distance, fields.swap, fields.swap_vectors
local move_object = restomod.func(mhk3.symbols.move_object)

local AWAY = fields.AWAY

local mine = {
    item = mhk3.items.mine, count = settings.mines, radius = 1.6, effect = "mine_time",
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
    item = mhk3.items.magnet, count = settings.magnets, radius = 5, effect = "held_time",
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

return {mine = mine, magnet = magnet}

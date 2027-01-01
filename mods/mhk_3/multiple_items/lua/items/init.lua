-- The kinds of items that stay in the world. Each has the functions init, clear, is_live, is_busy, swap and distance,
-- and move if it does not only lie around. With holds it says that an item has to stay with its owner for now. In all
-- of them `from` is a kart or a drop, which has the same fields. The drops of a kind are in the world, and the free
-- ones wait for a use.

local lying, soap, rocket = require "mod.items.lying", require "mod.items.soap", require "mod.items.rocket"

local kinds = {lying.mine, lying.magnet, soap, rocket, rocket = rocket}
for _, kind in ipairs(kinds) do kind.drops, kind.free = {}, {} end
rocket.drops = restomod.game.extra_rockets

return kinds

local piraten = restomod.game
local menu = restomod.menu

menu.toggle("infinite_ammo", "You never have to reload", function(on) piraten.infinite_ammo[0] = on and 1 or 0 end)
menu.toggle("freeze_time", "The clock stands still", function(on) piraten.freeze_time[0] = on and 1 or 0 end)
menu.action("add_time", "Get 10 more seconds", function()
    if piraten.in_round() then piraten.time[0] = piraten.time[0] + 10 * 65536 end
end)
menu.action("score", "Get 100 points", function()
    if piraten.in_round() then piraten.player.score = piraten.player.score + 100 end
end)

local multiplier = menu.number("multiplier", "Every hit gives this many times the points", {min = 1, max = 10})
piraten.on_points(function(_, points)
    if points > 0 then return points * multiplier.value end
end)

local every_shot_hits = menu.toggle("every_shot_hits", "A miss hits the nearest chicken")
piraten.on_miss(function()
    local chicken = every_shot_hits.on and piraten.nearest_chicken()
    if chicken then chicken.on_hit(chicken) end
end)

menu.toggle("slow_chickens", "Chickens fly at a quarter of their speed", piraten.slow_chickens)
menu.action("cannon", "The cannon that you get for 12 skulls", piraten.get_cannon)

local mh3 = restomod.game
local menu = restomod.menu

menu.toggle("infinite_ammo", "You never have to reload", restomod.patches{
    {0x40E846, "A3 60 CC 4A 00", "0F 1F 44 00 00"},  -- takes away a shell
})
menu.toggle("freeze_time", "The clock stands still", restomod.patches{
    {0x40FFA8, "A3 68 CD 4A 00", "0F 1F 44 00 00"},  -- sets the time that is left
})
menu.action("add_time", "Get 10 more seconds", function()
    if mh3.in_round() then mh3.time[0] = mh3.time[0] + 10 * 65536 end
end)
menu.action("score", "Get 100 points", function()
    if mh3.in_round() then mh3.player.score = mh3.player.score + 100 end
end)

local multiplier = menu.number("multiplier", "Every hit gives this many times the points", {min = 1, max = 10})
mh3.on_points(function(_, points)
    if points > 0 then return points * multiplier.value end
end)

local every_shot_hits = menu.toggle("every_shot_hits", "A miss hits the nearest chicken")
mh3.on_miss(function()
    local chicken = every_shot_hits.on and mh3.nearest_chicken()
    if chicken then chicken.on_hit(chicken) end
end)

-- The game has these two itself as rare events. It turns them off when a round starts, so they are set in every frame.
local slow_chickens = menu.toggle("slow_chickens", "Chickens fly at a quarter of their speed", function(on)
    if not on then mh3.slow_time[0] = 0 end
end)
local auto_gun = menu.toggle("auto_gun", "A second crosshair shoots for you", function(on)
    if not on then mh3.auto_gun[0] = 0 end
end)
restomod.on_frame(function()
    if not mh3.in_round() then return end
    if slow_chickens.on then mh3.slow_time[0] = 65536 end
    if auto_gun.on then mh3.auto_gun[0] = 1 end
end)

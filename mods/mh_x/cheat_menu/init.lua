local mhx = restomod.game
local menu = restomod.menu

menu.toggle("infinite_ammo", "You never have to reload", restomod.patches{
    {0x419C67, "49 B8 1E 00 00 00", "90 B8 1E 00 00 00"},  -- one shell less
})
menu.toggle("freeze_time", "The clock stands still", restomod.patches{
    {0x41B7C7, "A3 9C 1E 58 00", "0F 1F 44 00 00"},  -- sets the time that is left
})
menu.action("add_time", "Get 10 more seconds", function()
    if mhx.in_round() then mhx.time[0] = mhx.time[0] + 10 * 65536 end
end)
menu.action("score", "Get 100 points", function()
    if mhx.in_round() then mhx.add_points(100) end
end)

local multiplier = menu.number("multiplier", "Every hit gives this many times the points", {min = 1, max = 10})
mhx.on_points(function(_, points)
    if points > 0 then return points * multiplier.value end
end)

local every_shot_hits = menu.toggle("every_shot_hits", "A miss hits the nearest chicken")
mhx.on_miss(function()
    local chicken = every_shot_hits.on and mhx.nearest_chicken()
    if chicken then chicken.on_hit(chicken) end
end)

menu.toggle("slow_chickens", "Chickens fly at a quarter of their speed", mhx.slow_chickens)
menu.action("big_gun", "The gun that hits every chicken you see", mhx.get_big_gun)

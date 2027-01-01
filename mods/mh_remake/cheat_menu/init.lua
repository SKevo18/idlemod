local remake = restomod.game
local menu = restomod.menu

menu.toggle("infinite_ammo", "You never have to reload", restomod.patches{
    {0x40E49B, "48 A3 60 43 57 00", "90 A3 60 43 57 00"},  -- one shell less
})
menu.toggle("freeze_time", "The clock stands still", restomod.patches{
    {0x40FBC6, "01 05 F0 44 57 00", "66 0F 1F 44 00 00"},  -- sets the time that is left
})
menu.action("add_time", "Get 10 more seconds", function()
    if remake.in_round() then remake.time[0] = remake.time[0] + 10 * 65536 end
end)
menu.action("score", "Get 100 points", function()
    if remake.in_round() then remake.add_points(100) end
end)

local multiplier = menu.number("multiplier", "Every hit gives this many times the points", {min = 1, max = 10})
remake.on_points(function(_, points)
    if points > 0 then return points * multiplier.value end
end)

local every_shot_hits = menu.toggle("every_shot_hits", "A miss hits the nearest chicken")
remake.on_miss(function()
    local chicken = every_shot_hits.on and remake.nearest_chicken()
    if chicken then chicken.on_hit(chicken) end
end)

menu.toggle("slow_chickens", "Chickens fly at a quarter of their speed", remake.slow_chickens)

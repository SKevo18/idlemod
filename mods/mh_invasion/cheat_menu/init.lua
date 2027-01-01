local invasion = restomod.game
local menu = restomod.menu

menu.toggle("infinite_ammo", "You never have to reload", restomod.patches{
    {0x423659, "48 A3 64 72 5E 00", "90 A3 64 72 5E 00"},  -- one shell less
})
menu.toggle("freeze_time", "The clock stands still", restomod.patches{
    {0x427222, "A3 00 74 5E 00", "0F 1F 44 00 00"},  -- sets the time that is left
})
menu.action("add_time", "Get 10 more seconds", function()
    if invasion.in_round() then invasion.time[0] = invasion.time[0] + 10 * 65536 end
end)
menu.action("score", "Get 100 points", function()
    if invasion.in_round() then invasion.add_points(100) end
end)

local multiplier = menu.number("multiplier", "Every hit gives this many times the points", {min = 1, max = 10})
invasion.on_points(function(_, points)
    if points > 0 then return points * multiplier.value end
end)

local every_shot_hits = menu.toggle("every_shot_hits", "A miss hits the nearest chicken")
invasion.on_miss(function()
    local chicken = every_shot_hits.on and invasion.nearest_chicken()
    if chicken then chicken.on_hit(chicken) end
end)

menu.toggle("slow_chickens", "Chickens fly at a quarter of their speed", invasion.slow_chickens)

local before = 0
local heavy_shells = menu.toggle("heavy_shells", "Shells that hit everything near the cross", function(on)
    if on then before = invasion.player.heavy_shells else invasion.player.heavy_shells = before end
end)
restomod.on_frame(function()
    -- Reloading and a new round bring normal shells.
    if heavy_shells.on and invasion.player.heavy_shells == 0 then
        before, invasion.player.heavy_shells = 0, 1
    end
end)

local winter = restomod.game
local menu = restomod.menu

menu.toggle("infinite_ammo", "You never have to reload", restomod.patches{
    {0x40B8A9, "4A 89 15 40 DE 47 00", "90 89 15 40 DE 47 00"},  -- one shell less
})
menu.toggle("freeze_time", "The clock stands still", restomod.patches{
    {0x40D2B9, "A3 D0 7B 48 00", "0F 1F 44 00 00"},  -- sets the time that is left
})
menu.action("add_time", "Get 10 more seconds", function()
    if winter.in_round() then winter.time[0] = winter.time[0] + 10 * 65536 end
end)
menu.action("score", "Get 100 points", function()
    if winter.in_round() then winter.player.score = winter.player.score + 100 end
end)

local multiplier = menu.number("multiplier", "Every hit gives this many times the points", {min = 1, max = 10})
winter.on_points(function(_, points)
    if points > 0 then return points * multiplier.value end
end)

local every_shot_hits = menu.toggle("every_shot_hits", "A miss hits the nearest chicken")
winter.on_miss(function()
    local chicken = every_shot_hits.on and winter.nearest_chicken()
    if chicken then chicken.on_hit(chicken) end
end)

menu.toggle("slow_chickens", "Chickens fly at a quarter of their speed", winter.slow_chickens)

local before = 0
local special_shells = menu.toggle("special_shells", "Shells that also break stone and ice", function(on)
    if on then before = winter.player.special_shells else winter.player.special_shells = before end
end)
restomod.on_frame(function()
    -- A new round starts with normal shells.
    if special_shells.on and winter.player.special_shells == 0 then
        before, winter.player.special_shells = 0, 1
    end
end)

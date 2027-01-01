local mh1 = restomod.game
local menu = restomod.menu

menu.toggle("infinite_ammo", "You never have to reload", restomod.patches{
    {0x40797F, "40 83 F8 08", "90 83 F8 08"},  -- one more used shell
})
menu.toggle("freeze_time", "The clock stands still", mh1.freeze_time)
menu.action("add_time", "Get 10 more seconds", function() mh1.add_time(10) end)

local score = 0  -- in the last frame
menu.action("score", "Get 100 points", function()
    mh1.score[0] = mh1.score[0] + 100
    score = score + 100
end)
local multiplier = menu.number("multiplier", "Every hit gives this many times the points", {min = 1, max = 10})

local every_shot_hits = menu.toggle("every_shot_hits", "A miss hits the nearest chicken")
menu.toggle("slow_chickens", "Everything flies at a quarter of its speed", function(on)
    mh1.speed = on and 0.25 or 1
end)

restomod.on_frame(function()
    -- The code that adds points is in many places, so this looks for a higher score instead.
    if mh1.score[0] > score then
        mh1.score[0] = mh1.score[0] + (mh1.score[0] - score) * (multiplier.value - 1)
    end
    score = mh1.score[0]

    -- The game has just looked what is at the crosshair. The next shot hits that.
    if every_shot_hits.on and mh1.target[0] == -1 then mh1.target[0] = mh1.nearest_chicken() or -1 end
end)

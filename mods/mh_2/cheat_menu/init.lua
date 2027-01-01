local mh2 = restomod.game
local program = mh2.program
local menu = restomod.menu

menu.toggle("infinite_ammo", "You never have to reload", restomod.patches{
    {0x40F476, "42 89 96 10 66 00 00", "90 89 96 10 66 00 00"},  -- goes to the next shell
})
menu.toggle("freeze_time", "The clock stands still", restomod.patches{
    {0x40F1C5, "D8 A6 2C 01 00 00", "66 0F 1F 44 00 00"},  -- subtracts the frame time
})
menu.action("add_time", "Get 10 more seconds", function()
    if mh2.in_round() then program.time = program.time + 10 end
end)

local score = 0  -- in the last frame
menu.action("score", "Get 100 points", function()
    if not mh2.in_round() then return end
    program.score = program.score + 100
    score = score + 100
end)
local multiplier = menu.number("multiplier", "Every hit gives this many times the points", {min = 1, max = 10})
restomod.on_frame(function()
    -- The code that adds points is in many places, so this looks for a higher score instead.
    if mh2.in_round() and program.score > score then
        program.score = program.score + (program.score - score) * (multiplier.value - 1)
    end
    score = program.score
end)

local every_shot_hits = menu.toggle("every_shot_hits", "A miss hits the nearest chicken")
mh2.on_miss(function()
    if every_shot_hits.on then return mh2.nearest_chicken() end
end)
menu.toggle("slow_chickens", "Everything flies at a quarter of its speed", function(on)
    mh2.speed = on and 0.25 or 1
end)

local mhw, menu = restomod.game, restomod.menu

menu.toggle("infinite_ammo", "Shots do not use up bullets", restomod.patches{{0x44F958, "49", "90"}})
menu.toggle("invincible", "Hits do not cost a heart", restomod.patches{
    {0x44FA59, "FF 8E 88 01 00 00", "66 0F 1F 44 00 00"},
})
menu.toggle("freeze_time", "The time stands still", restomod.patches{{0x450126, "D8 64 24 5C", "0F 1F 40 00"}})

-- Each of the three levels has a function that says if its tasks are done, here they all return true.
menu.toggle("skip_tasks", "The next level opens without its tasks", restomod.patches{
    {0x450AC0, "57 8B F9 8B 87", "B0 01 C2 04 00"},
    {0x46A4D0, "56 8B F1 8B 86", "B0 01 C2 04 00"},
    {0x471600, "57 8B F9 8B 87", "B0 01 C2 04 00"},
})

menu.choice("score", "Add points to your score", {"100", "1000", "5000"}, function(points)
    local score = mhw.score()
    if not mhw.level() then return menu.print("There is no level yet") end
    score.score = score.score + tonumber(points)
end)

menu.action("finish_level", "Let the time run out now", function()
    local level = mhw.level()
    if not level then return menu.print("There is no level yet") end
    level.time_left = 0
end)

menu.action("unlock_levels", "Open all levels in the main menu", function()
    for _, event in ipairs {mhw.events.enable_level_1, mhw.events.enable_level_3, mhw.events.enable_shoot_out} do
        if not mhw.send(event) then return menu.print("The game is still loading") end
    end
end)

local speed = menu.number("game_speed", "Speed of the whole game", {min = 0.25, max = 3, step = 0.25, value = 1})
local debug_info = menu.toggle("debug_info", "Show pictures per second and more")

local clock_rate, info_shown
restomod.on_frame(function()
    local game, hud = mhw.game(), mhw.hud()
    if game then
        clock_rate = clock_rate or tonumber(game.clock_rate)
        game.clock_rate = clock_rate / speed.value
    end
    if hud and debug_info.on ~= info_shown then
        info_shown = debug_info.on
        hud.show_debug_info = info_shown and 1 or 0
    end
end)

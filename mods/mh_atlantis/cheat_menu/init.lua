local atlantis, menu = restomod.game, restomod.menu
local player = atlantis.player

local shield = menu.toggle("invincible", "A shield that stays, only pits still kill", function(on)
    if not on then player.shield_time = 0 end
end)

menu.toggle("infinite_ammo", "Shots, harpoons and grenades stay", restomod.patches{
    {0x4055B5, "83 86 9C 00 00 00 FF", "0F 1F 80 00 00 00 00"},
    {0x40562E, "83 86 A0 00 00 00 FF", "0F 1F 80 00 00 00 00"},
    {0x4056C2, "83 86 A4 00 00 00 FF", "0F 1F 80 00 00 00 00"},
})

local lives = menu.toggle("infinite_lives", "You do not lose lives", restomod.patches{
    {0x406391, "83 C0 FF", "0F 1F 00"},
})

menu.toggle("infinite_breath", "You can dive forever", restomod.patches{
    {0x4061DD, "83 86 A8 00 00 00 FF", "0F 1F 80 00 00 00 00"},
})

-- The second patch is for the time after the end of the level.
menu.toggle("freeze_time", "The time stands still", restomod.patches{
    {0x4062E2, "83 86 AC 00 00 00 FF", "0F 1F 80 00 00 00 00"},
    {0x406300, "83 C1 FF", "0F 1F 00"},
})

local max_jumps, max_jump_speed = atlantis.max_jumps[0], atlantis.max_jump_speed[0]
menu.toggle("air_jumps", "Jump in the air as often as you like", function(on)
    atlantis.max_jumps[0] = on and 1000000 or max_jumps
    atlantis.max_jump_speed[0] = on and 1000000 or max_jump_speed
end)

local first_lift = atlantis.first_lift[0]
menu.number("jump_power", "Power of your jumps", {min = 1, max = 2, step = 0.1}, function(value)
    atlantis.first_lift[0] = first_lift * value
end)

local speed = menu.number("speed", "Speed of the chicken", {min = 1, max = 3, step = 0.25}, function(value)
    if value == 1 then player.speed_factor = 0x1000 end
end)

menu.choice("give", "Give yourself something",
            {"ammo", "life", "key", "1000 points"}, function(name)
    if name == "ammo" then
        player.shots, player.harpoons, player.grenades = 99, 99, 99
    elseif name == "life" then
        player.lives = player.lives + 1
    elseif name == "key" then
        player.keys = player.keys + 1
    else
        player.points = player.points + 1000
    end
end)

menu.action("finish_level", "Finish this level now", function() atlantis.level_done[0] = 1 end)

restomod.on_frame(function()
    if shield.on then player.shield_time = atlantis.shield_time[0] end
    -- Without a life left, the game is over before the patched code runs.
    if lives.on and player.lives == 0 then player.lives = 1 end
    if speed.value > 1 then player.speed_factor = 0x1000 * speed.value end
end)

local game, menu = restomod.game, restomod.menu

menu.toggle("infinite_lives", "A death does not cost a life", restomod.patches{{0x43E7C4, "49", "90"}})

local infinite_ammo = menu.toggle("infinite_ammo", "Shots do not use up bullets", restomod.patches{
    {0x43AC9C, "FF 8E 10 01 00 00", "66 0F 1F 44 00 00"},
})

-- This keeps the shield of the game alive. Lava and the end of the time still kill, or the player would be stuck.
local invincible = menu.toggle("invincible", "A shield against enemies and traps", function(on)
    local player = game.player()
    -- With a little time left the game ends the shield itself, together with its sound.
    if not on and player then player.shield = math.min(player.shield, 0.01) end
end)

menu.toggle("freeze_time", "The time stands still", restomod.patches{{0x4061A7, "D8 64 24 5C", "0F 1F 40 00"}})

local speed = menu.number("speed", "How fast you run", {min = 0.5, max = 3, step = 0.25, value = 1})
local jump = menu.number("jump", "How fast you jump up", {min = 1, max = 2, step = 0.1, value = 1})

menu.choice("give", "Get bullets, a life or a shield", game.gifts, function(gift)
    local player = game.player()
    if not player then return menu.print("There is no level yet") end
    game.give(player, gift)
end)

menu.action("finish_level", "Complete this level", function()
    local level = game.level()
    if not level or not game.player() then return menu.print("There is no level yet") end
    level.completed = 1
end)

local levels = {}
for i = 1, 21 do levels[i] = tostring(i) end
menu.choice("next_level", "Level that the main menu continues with", levels, function(_, number)
    local next_level = game.next_level()
    if not next_level then return menu.print("The game is still loading") end
    next_level[0] = number
end)

restomod.on_frame(function()
    local player = game.player()
    if not player then return end
    if infinite_ammo.on then player.bullets = math.max(player.bullets, 1) end
    if invincible.on then player.shield = player.shield_max end
    game.scale(player, "running_speed", speed.value)
    game.scale(player, "jump_speed", jump.value)
    game.scale(player, "double_jump_speed", jump.value)
end)

local ffi = require "ffi"
local tiger, menu = idlemod.game, idlemod.menu
local scale = require "games.scale"()

-- Changes of health go through this code. The new code leaves it if they would hurt a player. There is no room for the
-- check for enemies that cannot be hurt at the moment, but the code for attacks also has one.
menu.toggle("invincible", "Attacks do not hurt you", tiger.engine_patches{
    {0x1018B9A6, "33 DB 3B FB 7D 0C F6 46 60 01 0F 86 46 01 00 00 3B FB 0F 84 3E 01 00 00",
                 "33 DB 3B FB 7F 12 8B 46 1C F6 80 8D 01 00 00 1E 74 06 E9 3F 01 00 00 90"},
})

-- The function that changes the Chi, written shorter to have room for a check: it does not take any from a player.
-- The other patch is for the icons of the skills, which show if there is enough.
local free_skills = tiger.engine_patches{
    {0x1018BB11, "55 8B EC 51 51 83 7D 08 00 56 8B F1 74 2D E8 CE 10 00 00 85 C0 7E 24 DB 45 08 8B CE D9 5D FC E8 BD 10 00 00 89 45 08 DB 45 08 51 8B CE D8 7D FC D8 46 70 D9 1C 24 E8 E2 01 00 00 5E C9 C2 04 00",
                 "55 8B EC 56 8B F1 83 7D 08 00 74 2B 7F 0C 8B 46 1C F6 80 8D 01 00 00 1E 75 1D E8 C2 10 00 00 85 C0 7E 14 50 DB 45 08 DA 34 24 D8 46 70 D9 1C 24 8B CE E8 E6 01 00 00 5E 5D C2 04 00 CC CC CC CC"},
}
local bright_icons = idlemod.patches{{0x415E13, "0F 8D D7 00 00 00", "90 E9 D7 00 00 00"}}
local infinite_chi = menu.toggle("infinite_chi", "Skills do not use up your Chi", function(on)
    free_skills(on)
    bright_icons(on)
end)

-- The game multiplies the damage of a player with the factor of the skill here. The new code also multiplies it with
-- a number of this script, which is negative, because damage is a negative change of health.
local damage_factor = ffi.new("float[1]", -1)
local address = tonumber(ffi.cast("uintptr_t", damage_factor))
local factor_bytes = ("%02X %02X %02X %02X"):format(bit.band(address, 0xFF), bit.band(bit.rshift(address, 8), 0xFF),
                                                    bit.band(bit.rshift(address, 16), 0xFF), bit.rshift(address, 24))
local more_damage = idlemod.patches{
    {0x43D6E6, "8B 4D 18 F7 D8 89 01 8B 4F 28 FF 15 E0 5B 48 00 8B 55 18 DA 0A E8 50 56 03 00 8B 4D 18 8B 55 0C 89 01",
               "50 DB 04 24 59 8B 4F 28 D8 89 A8 00 00 00 D8 0D " .. factor_bytes .. " E8 51 56 03 00 8B 4D 18 8B 55 0C 89 01 90"},
}
menu.number("damage", "Damage of your attacks", {min = 1, max = 20}, function(value)
    damage_factor[0] = -value
    more_damage(value ~= 1)
end)

-- The patch allows the second jump before the player has learned it.
local second_jump = tiger.engine_patches{{0x1017E2BF, "0F 84 33 02 00 00", "66 0F 1F 44 00 00"}}
local normal_end = tiger.second_jump_end[0]
local air_jumps = menu.toggle("air_jumps", "Jump in the air as often as you like", function(on)
    second_jump(on)
    tiger.second_jump_end[0] = on and 1000000 or normal_end
end)

local jump_power = menu.number("jump_power", "Power of your jumps", {min = 1, max = 3, step = 0.25})
local speed = menu.number("speed", "Speed of your moves and attacks", {min = 1, max = 3, step = 0.25})
local enemy_speed = menu.number("enemy_speed", "Speed of enemies and objects", {min = 0.25, max = 2, step = 0.25, value = 1})
local game_speed = menu.number("game_speed", "Speed of the whole game", {min = 0.25, max = 3, step = 0.25, value = 1})

menu.choice("give", "Give yourself something", {"1000 gold", "5 skill points", "4 attribute points"}, function(name)
    local players = tiger.players()
    if #players == 0 then return menu.print("There is no player yet") end
    for _, player in ipairs(players) do
        local stats, inventory = tiger.stats(player), tiger.inventory(player)
        if name == "1000 gold" then
            if inventory then inventory.money = inventory.money + 1000 end
        elseif stats and name == "5 skill points" then
            stats.skill_points = stats.skill_points + 5
        elseif stats then
            stats.attribute_points = stats.attribute_points + 4
        end
    end
end)

local function scale_clock(name, factor)
    local clock = tiger.clock(name)
    if clock then scale(name, clock, "speed", factor) end
end

idlemod.on_frame(function()
    -- The game changes these values itself, for example when time slows down.
    scale_clock("player", speed.value)
    scale_clock("others", enemy_speed.value)
    scale_clock("game", game_speed.value)
    scale("jump", tiger.jump_speed, 0, jump_power.value)
    scale("second_jump", tiger.second_jump_speed, 0, jump_power.value)

    for _, player in ipairs(tiger.players()) do
        local stats, actor = tiger.stats(player), tiger.actor(player)
        if infinite_chi.on and stats then stats.mana = 1 end
        -- After a second jump the player can jump again, as if it was the first one.
        if air_jumps.on and actor and actor.jumps > 1 then actor.jumps = 1 end
    end
end)

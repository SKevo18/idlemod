local dvs, menu = restomod.game, restomod.menu

-- Calls a function for each running script of the kinds. Between levels there is no player.
local function each(kinds, handler)
    for _, kind in ipairs(kinds) do
        for _, script in ipairs(dvs.scripts(kind)) do handler(script, kind) end
    end
end

-- The chicken does not die in a pit while it is invulnerable, and falls forever. The patch turns off that check, which
-- is `if m_isInvulnerable` in kill_player_void. The mounts do not have it.
local function pits_kill(script, on) script:patch(0x7E0, "01 83", "79 80", on) end

local invincible = menu.toggle("invincible", "Only pits still kill you", function(on)
    each({"player"}, function(script) pits_kill(script, on) end)
    if not on then each({"player", "mount"}, function(script) script:member("m_isInvulnerable")[0] = 0 end) end
end)

-- player_died subtracts 1 from m_playerNumOfLives, here it subtracts 0.
local function keep_lives(script, on) script:patch(0x904, "79 81", "79 80", on) end

local lives = menu.toggle("infinite_lives", "You do not lose lives", function(on)
    each({"menu"}, function(script) keep_lives(script, on) end)
end)

local air_jumps = menu.toggle("air_jumps", "Jump in the air as often as you like")

-- The numbers that the scripts read from the files of a level, before a cheat changes them.
local originals = setmetatable({}, {__mode = "k"})
local JUMPS = {
    "m_velocityFirst", "m_velocitySecond", "m_velocityMushroomAndJump", "m_mushroomVelocity", "m_hammerVelocityFirst",
    "m_hammerVelocitySecond", "m_pumpkingunVelocityFirst", "m_pumpkingunVelocitySecond",
}

local function scale(script, name, factor)
    local member = script:member(name)
    if member == nil then return end
    originals[script] = originals[script] or {}
    originals[script][name] = originals[script][name] or member[0]
    member[0] = originals[script][name] * factor
end

local function scale_jumps(script, factor)
    for _, name in ipairs(JUMPS) do scale(script, name, factor) end
end

local jump_power = menu.number("jump_power", "Power of your jumps", {min = 1, max = 2.5, step = 0.25}, function(value)
    each({"player", "mount"}, function(script) scale_jumps(script, value) end)
end)

local rapid_fire = menu.toggle("rapid_fire", "The pumpkin gun shoots four times as fast", function(on)
    each({"player"}, function(script) scale(script, "m_fireDelay", on and 0.25 or 1) end)
end)

local function add(name, number)
    local scripts = dvs.scripts("menu")
    if #scripts == 0 then return menu.print("The game is still loading") end
    for _, script in ipairs(scripts) do
        local member = script:member(name)
        member[0] = member[0] + number
    end
end

menu.choice("coins", "Add coins, shown with the next coin", {"10", "25", "100"}, function(number)
    add("m_playerLevelCoins", tonumber(number))
end)

menu.choice("lives", "Add lives, shown with the next change", {"1", "5", "10"}, function(number)
    add("m_playerNumOfLives", tonumber(number))
end)

menu.action("unlock_levels", "Open all levels on the world map", function()
    local found = false
    each({"profile"}, function(script)
        if script:member("m_saveGameData")[0] == 0 then return end
        -- An array with the text "1" for every level that is open. The first level always is.
        local levels = script:member("m_levelUnlocked")[0]
        if levels == nil or levels.list.count == 0 then return end
        local texts = require("ffi").cast("dvs_string **", levels.list.data)
        for i = 1, levels.list.count - 1 do
            if texts[i] ~= texts[0] then
                texts[0].references = texts[0].references + 1
                texts[i] = texts[0]
            end
        end
        found = true
    end)
    if not found then menu.print("There is no saved game yet, start a campaign first") end
end)

menu.number("game_speed", "Speed of the whole game", {min = 0.25, max = 2, step = 0.25, value = 1}, dvs.set_speed)

dvs.on_script(function(script, kind)
    if kind == "menu" then return keep_lives(script, lives.on) end
    if kind == "profile" then return end
    scale_jumps(script, jump_power.value)
    if kind == "player" then
        pits_kill(script, invincible.on)
        scale(script, "m_fireDelay", rapid_fire.on and 0.25 or 1)
    end
end)

restomod.on_frame(function()
    if not invincible.on and not air_jumps.on then return end
    each({"player", "mount"}, function(script)
        if invincible.on then script:member("m_isInvulnerable")[0] = 1 end
        -- The second jump works in the air, and after it the game thinks that it was the first.
        local jumps = script:member("m_jumpCnt")
        if air_jumps.on and jumps[0] > 1 then jumps[0] = 1 end
    end)
end)

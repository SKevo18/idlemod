local bit, ffi = require "bit", require "ffi"
local values = require "lib.values"
local mhdc, menu = restomod.game, restomod.menu

local infinite_ammo = menu.toggle("infinite_ammo", "Shoot without using ammo or reloading", function(on)
    local game = mhdc.game()
    if game and not on then game.cheats = bit.band(game.cheats, bit.bnot(mhdc.cheats.endless_ammo)) end
end)
local last_score
local score_factor = menu.number("score_factor", "Points count this many times", {min = 1, max = 10})
menu.action("add_score", "Get 1000 points", function()
    local game = mhdc.level()
    if not game then return menu.print("this works only in a level") end
    game.score = game.score + 1000
    last_score = game.score -- so that score_factor does not count
end)
local target_speed = menu.number("target_speed", "Speed of the targets", {min = 0.25, max = 2, step = 0.25, value = 1})
local game_speed = menu.number("game_speed", "Speed of the whole game", {min = 0.25, max = 2, step = 0.25, value = 1})
menu.action("win_level", "Finish the level", function()
    local game = mhdc.level()
    if not game or game.can_shoot == 0 then return menu.print("this works only in a level") end
    for i = 0, 2 do game.wanted[i] = 0 end
end)

-- Like lib/scale.lua, but a target that turns around only changes the sign of its speed.
local scaled = {}
local function scale(target, factor)
    local key = values.address(target)
    local normal, now = scaled[key], math.abs(target.speed)
    if not normal or now ~= normal.now then
        normal = {value = now}
        scaled[key] = normal
    end
    target.speed = (target.speed < 0 and -1 or 1) * normal.value * factor
    normal.now = math.abs(target.speed)
end

restomod.on_frame(function()
    local game = mhdc.level()
    if not game then
        scaled, last_score = {}, nil
        return
    end

    if infinite_ammo.on then game.cheats = bit.bor(game.cheats, mhdc.cheats.endless_ammo) end

    if game.can_shoot == 1 and last_score and game.score > last_score then
        game.score = game.score + (game.score - last_score) * (score_factor.value - 1)
    end
    last_score = game.score

    for _, target in ipairs(mhdc.targets()) do scale(target, target_speed.value) end
    if game.is_paused == 0 and game.time_rate > 0 then game.time_rate = game_speed.value end
end)

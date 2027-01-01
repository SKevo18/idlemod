-- The nametag of the ghost, and what happened to the last run.

local ghosts = require "online.ghosts"
local karts = require "games.mhk_4.races.karts"
local hud_parts = require "games.mhk_4.ui.hud"
local our = require "mod.trial"
local mhk4 = restomod.game

-- News only come after the finish, when the window with the results covers the place for messages of online races.
local BELOW_RESULTS = 0.89

local hud -- {root, show_nametags, news}

local function create_hud()
    local root, build = hud_parts.create("Ghosts_hud")
    hud = {root = root, show_nametags = hud_parts.nametags(root, build, 1),
           news = hud_parts.message(root, build, BELOW_RESULTS)}
end

restomod.hook(mhk4.symbols.draw_projectiles, function(original, list, time, step, camera)
    original(list, time, step, camera)
    local game_race, trial = our.race(), our.trial
    if not game_race then return end
    if not hud then create_hud() end

    hud_parts.set(hud.news, ghosts.news() or "")
    local x, y, distance
    if trial.ghost and not trial.is_gone() then
        x, y, distance = karts.nametag(game_race.karts[our.GHOST - 1])
    end
    hud.show_nametags(x and {{text = trial.ghost.name, x = x, y = y, distance = distance}} or {})
end)

local function delete()
    if hud then mhk4.gui.destroy(hud.root) end
    hud = nil
end

return {delete = delete}

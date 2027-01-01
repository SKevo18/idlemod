-- The ghost on the minimap, its name over the race, and what happens to the run of the player.

local ghosts = require "online.ghosts"
local hud = require "games.mhk_3.ui.hud"
local trial = require "mod.race.trial"
local symbols = restomod.game.symbols

local GHOST = trial.GHOST

local move_dot, show_dot = restomod.func(symbols.move_dot), restomod.func(symbols.show_dot)
local hide_dot = restomod.func(symbols.hide_dot)

-- The place "1/1" and the points on the minimap
restomod.hook(symbols.update_minimap, function(original, game)
    local current = trial.current
    if not current or current.game ~= game then return original(game) end
    trial.without_ghost(original, game)
    if not current.ghost then return end
    local state, is_out = current.ghost.puppet.state, current.ghost.puppet.is_out
    if not state or is_out then return hide_dot(game.hud, GHOST) end
    show_dot(game.hud, GHOST)
    move_dot(game.hud, GHOST, state.x, state.z)
end)

local show_hud = hud.new()

local function put_name(put, ghost)
    local state, is_out = ghost.puppet.state, ghost.puppet.is_out
    if not state or is_out then return end
    local x, y, distance = hud.nametag(state)
    if x then hud.put_nametags(put, {{slot = 1, text = ghost.name, x = x, y = y, distance = distance}}) end
end

restomod.hook(symbols.draw_scene, function(original, scene, time, camera)
    original(scene, time, camera)
    local current = trial.current
    if not current or current.game.scene ~= scene then return end
    show_hud(current.game, function(put)
        if current.ghost then put_name(put, current.ghost) end
        hud.put_messages(put, {ghosts.news()})
    end)
end)

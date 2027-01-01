-- Nametags, messages and standings over an online race.

local mp = require "online.multiplayer"
local builder = require "games.mhk_4.ui.builder"
local hud_parts = require "games.mhk_4.ui.hud"
local our = require "mod.session"
local mhk4 = restomod.game
local gui = mhk4.gui

local YELLOW, WHITE = builder.YELLOW, builder.WHITE
local MAX_PLAYERS, MAX_MESSAGES = 7, 4

local hud

local function create_hud()
    local root, build = hud_parts.create("Online_hud")
    hud = {root = root, show_nametags = hud_parts.nametags(root, build, MAX_PLAYERS - 1), messages = {}, standings = {}}
    for i = 1, MAX_MESSAGES do
        local area = {0.1, 0.17 + i * 0.05, 0.9, 0.22 + i * 0.05}
        hud.messages[i] = {window = build.label(root, area, 26, "HorzCentred", YELLOW), text = ""}
    end
    hud.frame = build.image(root, {0.01, 0.26, 0.36, 0.64}, true, true)
    gui.show(hud.frame, false)
    for i = 1, MAX_PLAYERS do
        local y = 0.03 + (i - 1) * 0.134
        hud.standings[i] = {
            name = {window = build.label(hud.frame, {0.05, y, 0.7, y + 0.125}, 18), text = ""},
            detail = {window = build.label(hud.frame, {0.6, y, 0.95, y + 0.125}, 18, "RightAligned"), text = ""},
        }
    end
end

-- Runs while the game draws a race, between the scene and the HUD. The start window of the game already says that the
-- others are not there yet.
local function draw(is_waiting)
    local content = mp.hud()
    if not content then return end
    if not hud then create_hud() end
    if is_waiting then table.remove(content.messages, 1) end

    hud.show_nametags(content.nametags)
    for i, label in ipairs(hud.messages) do hud_parts.set(label, content.messages[i] or "") end

    local standings = content.standings
    if (standings ~= nil) ~= hud.shows_standings then
        hud.shows_standings = standings ~= nil
        gui.show(hud.frame, hud.shows_standings)
    end
    for i, line in ipairs(standings and hud.standings or {}) do
        local entry = standings[i]
        local colour = entry and entry.is_own and YELLOW or WHITE
        hud_parts.set(line.name, entry and ("%d. %s"):format(entry.place, entry.name) or "", colour)
        hud_parts.set(line.detail, entry and entry.detail or "", colour)
    end
end

restomod.hook(mhk4.symbols.draw_projectiles, function(original, list, time, step, camera)
    original(list, time, step, camera)
    local game_race = our.race()
    if not game_race then return end
    draw(not our.session.released)
    -- The game waits for the others after the finish. The standings are there and say more.
    if mhk4.player().finished ~= 0 then gui.show(game_race.hud.start_window, false) end
end)

local function delete()
    if hud then gui.destroy(hud.root) end
    hud = nil
end

return {delete = delete}

-- The page of a room, with its settings, its players and the results of the last race.

local parts = require "games.mhk_4.ui.parts"
local add_players = require "mod.menu.players"
local gui = restomod.game.gui

local MAX_RESULTS = 7

return function(page, build)
    local root, owner = page.root, page.owner
    local update_frame, update_driver = parts.add_frame(page, build), parts.add_driver(page, build, 0.105)
    local settings = {}
    for i, id in ipairs {"pick", "laps", "class"} do
        local y = 0.11 + (i - 1) * 0.115
        settings[id] = {
            label = build.label(root, {0.56, y, 0.97, y + 0.04}, 18, "HorzCentred"),
            value = build.label(root, {0.63, y + 0.04, 0.9, y + 0.105}, 26, "HorzCentred"),
            less = build.arrow(root, {0.575, y + 0.04, 0.624, y + 0.105}, "Left", owner.change(id, -1)),
            more = build.arrow(root, {0.906, y + 0.04, 0.955, y + 0.105}, "Right", owner.change(id, 1)),
        }
    end
    local update_players = add_players(page, build, {0.03, 0.525, 0.56, 0.88}, 0.85, 0.066)
    local results_frame = build.image(root, {0.58, 0.525, 0.97, 0.88}, true, true)
    local results = {}
    for i = 1, MAX_RESULTS do
        local y = 0.03 + (i - 1) * 0.134
        results[i] = {
            name = build.label(results_frame, {0.05, y, 0.7, y + 0.125}, 18),
            time = build.label(results_frame, {0.6, y, 0.95, y + 0.125}, 18, "RightAligned"),
        }
    end
    local start_button = build.round_button(root, "{{0.92,0},{0.895,0},{1,-10},{1,-10}}", "Start", owner.press("start"))
    local start_label = build.label(root, "{{0.65,0},{0.895,0},{0.92,-10},{1,-10}}", 26, "RightAligned")

    function page.update()
        update_frame()
        update_driver()
        update_players()
        for id, setting in pairs(settings) do
            local row = owner.row(id)
            gui.set_text(setting.label, row and row.label or "")
            gui.set_text(setting.value, row and row.value or "")
            local can_change = row ~= nil and row.change ~= nil
            gui.show(setting.less, can_change)
            gui.show(setting.more, can_change)
        end
        gui.show(results_frame, #owner.view.results > 0)
        for i, line in ipairs(results) do
            local result = owner.view.results[i]
            gui.set_text(line.name, result and ("%d. %s"):format(i, result.name) or "")
            gui.set_text(line.time, result and result.time or "")
        end
        local start = owner.row("start")
        gui.show(start_button, start ~= nil)
        gui.set_text(start_label, start and start.label or "")
    end
end

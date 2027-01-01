-- The page with the choices of the player and the leaderboard.

local parts = require "games.mhk_4.ui.parts"
local add_list = require "mod.menu.leaderboard"
local gui = restomod.game.gui

-- A value between two arrows
local function add_choice(page, build, id, area)
    local owner, root = page.owner, page.root
    local left, top, right = unpack(area)
    build.arrow(root, {left, top, left + 0.049, top + 0.064}, "Left", owner.change(id, -1))
    build.arrow(root, {right - 0.049, top, right, top + 0.064}, "Right", owner.change(id, 1))
    local label = build.label(root, {left + 0.049, top, right - 0.049, top + 0.064}, 26, "HorzCentred")
    return function()
        local row = owner.row(id)
        gui.set_text(label, id == "laps" and row.value .. " " .. row.label
                            or id == "upload" and ("%s: %s"):format(row.label, row.value) or row.value)
    end
end

return function(page, build)
    local root, owner = page.root, page.owner
    local updates = {
        parts.add_frame(page, build), parts.add_driver(page, build, 0.105),
        add_choice(page, build, "track", {0.48, 0.105, 0.97}), add_choice(page, build, "class", {0.48, 0.175, 0.72}),
        add_choice(page, build, "laps", {0.73, 0.175, 0.97}), add_choice(page, build, "show", {0.48, 0.245, 0.97}),
        add_choice(page, build, "upload", {0.03, 0.66, 0.44}),
    }
    local update_name, name_frame = parts.add_input(page, build, "name", {0.03, 0.51, 0.44}, 16)
    updates[#updates + 1] = update_name
    local submit = build.button(root, {0.03, 0.735, 0.44, 0.805}, owner.press("submit"), 18)
    local alone = build.button(root, {0.03, 0.81, 0.44, 0.88}, owner.press("alone"))
    local update_list = add_list(page, build, {0.48, 0.325, 0.97, 0.88})

    function page.update()
        for _, update in ipairs(updates) do update() end
        local row = owner.row("submit")
        gui.show(submit, row ~= nil)
        if row then gui.set_text(submit, ("%s: %s"):format(row.label, row.value)) end
        gui.set_text(alone, owner.row("alone").label)
    end

    function page.frame()
        name_frame()
        update_list()
    end
end

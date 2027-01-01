-- The first page, with the name, the driver and the ways into a room.

local parts = require "games.mhk_4.ui.parts"
local gui = restomod.game.gui

return function(page, build)
    local root, owner = page.root, page.owner
    local update_frame, update_driver = parts.add_frame(page, build), parts.add_driver(page, build, 0.2)
    local update_name, name_frame = parts.add_input(page, build, "name", {0.55, 0.13, 0.95}, 16)
    local buttons = {
        quick = build.button(root, {0.55, 0.31, 0.95, 0.385}, owner.press("quick")),
        create = build.button(root, {0.55, 0.4, 0.95, 0.475}, owner.press("create")),
    }
    local update_code, code_frame = parts.add_input(page, build, "code", {0.55, 0.55, 0.95}, 5)
    buttons.join = build.button(root, {0.55, 0.705, 0.95, 0.78}, owner.press("join"))

    function page.update()
        update_frame()
        update_driver()
        update_name()
        update_code()
        for id, button in pairs(buttons) do gui.set_text(button, owner.row(id).label) end
    end

    function page.frame()
        name_frame()
        code_frame()
    end
end

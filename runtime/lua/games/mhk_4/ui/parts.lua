-- Parts that several pages of mods have, in places like those of the game's own pages Lobby.layout and
-- SingleRace.layout. Each function makes the windows and returns one that shows the current view in them.

local builder = require "games.mhk_4.ui.builder"
local gui = require "games.mhk_4.ui.gui"

local YELLOW = builder.YELLOW

local parts = {}

-- Title, error and the button for going back
function parts.add_frame(page, build)
    local root, owner = page.root, page.owner
    local title = build.label(root, {0.1, 0.0255, 0.9, 0.0895}, 34, "HorzCentred", YELLOW)
    local message = build.label(root, {0.27, 0.9, 0.73, 0.975}, 26, "HorzCentred", YELLOW)
    build.round_button(root, "{{0,10},{0.895,0},{0.08,0},{1,-10}}", "ArrowLeft", owner.back)
    local back = build.label(root, "{{0.08,10},{0.895,0},{0.27,0},{1,-10}}", 26)
    return function()
        gui.set_text(title, owner.view.title)
        gui.set_text(message, owner.view.message or "")
        gui.set_text(back, owner.view.back)
    end
end

-- The picture of the driver between two arrows, and the name below
function parts.add_driver(page, build, top)
    local root, owner = page.root, page.owner
    local image = build.image(root, {0.0879, top, 0.3818, top + 0.3238})
    build.arrow(root, {0.0295, top + 0.2186, 0.0783, top + 0.2828}, "Left", owner.change("driver", -1))
    build.arrow(root, {0.392, top + 0.2186, 0.4408, top + 0.2828}, "Right", owner.change("driver", 1))
    local name = build.label(root, {0.0879, top + 0.33, 0.3818, top + 0.395}, 26, "HorzCentred")
    return function()
        local row = owner.row("driver")
        gui.set(image, "Image", ("set:Portraits image:%s_Large_Normal"):format(builder.DRIVER_IMAGES[row.driver]))
        gui.set_text(name, row.value)
    end
end

-- A label and a field below it for typing. The windows of the game take the letters. The shared code gets the text, and
-- what it does not take goes away. This returns two functions, for a new view and for each picture.
function parts.add_input(page, build, id, area, length)
    local owner, text = page.owner, nil
    local left, top, right = unpack(area)
    local label = build.label(page.root, {left, top, right, top + 0.062}, 26)
    local edit = build.edit(page.root, {left, top + 0.065, right, top + 0.133}, length)
    local function update() gui.set_text(label, owner.row(id).label) end
    local function frame()
        local row, typed = owner.row(id), gui.text(edit)
        if text and typed ~= text then
            text = typed
            row.set(typed)
        elseif row.value ~= text then
            text = row.value
            gui.set_text(edit, row.value)
        end
    end
    return update, frame
end

return parts

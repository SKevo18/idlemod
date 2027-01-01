-- Windows of mods over a race of Moorhuhn Kart Thunder, in the fonts of the game. The mouse does not notice them. They
-- have to change in a hook of draw_projectiles, between the scene and the windows of the game.

local mhk4 = require "games.mhk_4"
local builder = require "games.mhk_4.ui.builder"
local gui = mhk4.gui

local NAMETAG_RANGE = 120

local hud = {}

-- Returns a window over the whole picture, which the caller has to destroy, and a builder for windows in it.
function hud.create(name)
    local root = gui.create(mhk4.program().root_window, "DefaultWindow", name, {
        UnifiedMaxSize = "{{1,0},{1,0}}", UnifiedAreaRect = "{{0,0},{0,0},{1,0},{1,0}}",
        MousePassThroughEnabled = "True",
    })
    gui.move_to_back(root)
    return root, builder.new(name)
end

-- A new text or colour makes CEGUI draw the window again, so only the changes count. A label is {window = ...}.
function hud.set(label, text, colour)
    if label.text ~= text then
        label.text = text
        gui.set_text(label.window, text)
    end
    if colour and label.colour ~= colour then
        label.colour = colour
        gui.set(label.window, "TextColours", builder.colours(colour))
    end
end

-- A label for a message to the player. The top is a part of the height of the picture.
function hud.message(root, build, top)
    return {window = build.label(root, {0.1, top, 0.9, top + 0.05}, 26, "HorzCentred", builder.YELLOW), text = ""}
end

-- Returns a function that shows a list of up to count {text, x, y, distance}.
function hud.nametags(root, build, count)
    local labels = {}
    for i = 1, count do labels[i] = {window = build.label(root, {0, 0, 0.4, 0.06}, 26, "HorzCentred"), text = ""} end
    return function(tags)
        local width, height = restomod.screen()
        for i, label in ipairs(labels) do
            local tag = tags[i]
            local is_near = tag and tag.distance < NAMETAG_RANGE
            hud.set(label, is_near and tag.text or "")
            if is_near then gui.move(label.window, tag.x - 0.2 * width, tag.y - 0.06 * height) end
        end
    end
end

return hud

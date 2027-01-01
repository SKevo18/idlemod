-- Texts of mods over a race of Moorhuhn Kart 3, in the fonts of the game. Each is a pair of windows, the lower one is a
-- shadow. They have to change in a hook of draw_scene, after the world, when the camera is the one of this picture.

local geometry = require "lib.geometry"
local mhk3 = require "games.mhk_3"
local gui = require "games.mhk_3.ui.gui"

local FARTHEST, NEAR = 120, 25 -- units of the game

local hud = {}
local forget_all = {}

-- Returns show(race, fill). It calls fill(put) for each picture, and only the texts that fill has put there stay.
--
--   put(key, x, y, width, height, text, options)     the options are font, align and color, which stays as it is
function hud.new()
    local board, texts

    local function put(key, x, y, width, height, text, options)
        local known = texts[key]
        if not known or known.font ~= options.font then
            if known then
                gui.destroy(known.shadow)
                gui.destroy(known.window)
            end
            known = {font = options.font, text = text}
            local shadow = {font = options.font, align = options.align}
            known.shadow = gui.label(board, x + 2, y + 2, width, height, text, shadow)
            options.color = options.color or gui.WHITE
            known.window = gui.label(board, x, y, width, height, text, options)
            texts[key] = known
        end
        known.is_used = true
        gui.move(known.shadow, x + 2, y + 2)
        gui.move(known.window, x, y)
        if known.text ~= text then
            known.text = text
            gui.set_text(known.shadow, text)
            gui.set_text(known.window, text)
        end
        if not known.is_visible then
            known.is_visible = true
            gui.set_visible(known.shadow, true)
            gui.set_visible(known.window, true)
        end
    end

    forget_all[#forget_all + 1] = function() board, texts = nil, nil end

    return function(race, fill)
        if not board then
            board = gui.window(race.hud.sheet, "StaticImage", 0, 0, gui.WIDTH, gui.HEIGHT,
                               {FrameEnabled = "False", BackgroundEnabled = "False"})
            gui.move_to_back(board)
            texts = {}
        end
        for _, known in pairs(texts) do known.is_used = false end
        fill(put)
        for _, known in pairs(texts) do
            if not known.is_used and known.is_visible then
                known.is_visible = false
                gui.set_visible(known.shadow, false)
                gui.set_visible(known.window, false)
            end
        end
    end
end

-- The nametags to show. Of two names at the same place only the nearer one can be read.
local function readable(tags)
    local kept = {}
    for _, tag in ipairs(tags) do
        if tag.distance < FARTHEST then kept[#kept + 1] = tag end
    end
    table.sort(kept, function(a, b) return a.distance < b.distance end)
    local shown, width, height = {}, restomod.screen()
    for _, tag in ipairs(kept) do
        local is_free = true
        for _, other in ipairs(shown) do
            local x, y = math.abs(tag.x - other.x), math.abs(tag.y - other.y)
            is_free = is_free and (x > width * 0.16 or y > height * 0.03)
        end
        if is_free then shown[#shown + 1] = tag end
    end
    return shown
end

-- Where the name of a kart at a place is in the picture: x, y, distance, or nil if it is behind the camera.
function hud.nametag(at)
    local view, projection = restomod.transforms()
    if view then return geometry.project(view, projection, at.x, at.y + 1.5, at.z) end
end

-- Puts names over karts, from a list of {slot, text, x, y, distance}.
function hud.put_nametags(put, tags)
    local screen_width, screen_height = restomod.screen()
    for _, tag in ipairs(readable(tags)) do
        local x, y = tag.x / screen_width * gui.WIDTH, tag.y / screen_height * gui.HEIGHT
        put("name" .. tag.slot, x - 200, y - 28, 400, 28, tag.text,
            {font = tag.distance < NEAR and "Medium" or "Small", align = "HorzCentred"})
    end
end

-- Puts messages below the top of the display, from a list of texts. A window with results begins below the first one.
function hud.put_messages(put, messages)
    for i, message in ipairs(messages) do
        put("message" .. i, 12, 96 + i * 34, 1000, 32, message, {font = "LargeItalic", align = "HorzCentred"})
    end
end

-- The windows belong to the display of the race and go away with it.
restomod.hook(mhk3.symbols.unload_race, function(original, race)
    for _, forget in ipairs(forget_all) do forget() end
    return original(race)
end)

return hud

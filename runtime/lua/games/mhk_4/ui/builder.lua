-- Makes windows for mods out of those of Moorhuhn Kart Thunder, with its buttons, frames, fonts and pictures.

local gui = require "games.mhk_4.ui.gui"

local builder = {
    TRACK_IMAGES = {"Berlin", "Sydney", "Macao", "StPetersburg", "MexicoCity", "Peking", "USA", "LasVegas", "Dubai"},
    DRIVER_IMAGES = {"Moorhuhn", "Alien", "Pumpkin", "Affe", "Hank", "Kroet", "Frog"},
    NOTHING = "set:Speed image:FullTransparentBrush",
    YELLOW = "FFFFEC18", WHITE = "FFFFFFFF",
}

function builder.colours(colour) return ("tl:%s tr:%s bl:%s br:%s"):format(colour, colour, colour, colour) end

-- An area is {left, top, right, bottom} as parts of the parent, or a text as in the layout files.
function builder.rect(area)
    return type(area) == "string" and area or ("{{%.6f,0},{%.6f,0},{%.6f,0},{%.6f,0}}"):format(unpack(area))
end

-- Makes windows below a parent. All names start with the one of the page.
function builder.new(page)
    local build, count = {}, 0
    local function create(parent, kind, area, properties)
        count = count + 1
        properties.UnifiedAreaRect, properties.UnifiedMaxSize = builder.rect(area), "{{1,0},{1,0}}"
        return gui.create(parent, kind, ("%s/%d"):format(page, count), properties)
    end
    function build.label(parent, area, size, align, colour)
        return create(parent, "Speed/StaticText", area, {
            Font = "Comic-" .. size, HorzFormatting = align or "LeftAligned",
            TextColours = builder.colours(colour or builder.WHITE),
        })
    end
    function build.image(parent, area, has_frame, has_background)
        return create(parent, "Speed/StaticImage", area, {FrameEnabled = has_frame and "True" or "False",
                                                          BackgroundEnabled = has_background and "True" or "False"})
    end
    function build.edit(parent, area, length)
        return create(parent, "Speed/Editbox", area, {Font = "Comic-26", MaxTextLength = tostring(length)})
    end
    function build.button(parent, area, handler, size)
        local button = create(parent, "Speed/TextButton", area, {Font = "Comic-" .. (size or 26)})
        gui.on_click(button, handler)
        return button
    end
    function build.picture_button(parent, area, image, handler)
        local button = create(parent, "Speed/ImageButton", area, {
            NormalImage = image, HoverImage = image, PushedImage = image, DisabledImage = image,
            ZOrderChangeEnabled = "False", -- otherwise a click brings it in front of what is on it
        })
        gui.on_click(button, handler)
        return button
    end
    function build.arrow(parent, area, direction, handler)
        local icon = "set:Speed image:IconArrow" .. direction
        local button = create(parent, "Speed/IconButton", area, {
            IconNormal = icon .. "Normal", IconPushed = icon .. "Pushed",
        })
        gui.on_click(button, handler)
        return button
    end
    function build.round_button(parent, area, icon, handler)
        icon = "set:Speed image:RoundButtonGold" .. icon
        local button = create(parent, "Speed/RoundButton", area, {
            IconNormal = icon .. "Normal", IconHover = icon .. "Hover", IconPushed = icon .. "Pushed",
            IconPushedOff = icon .. "Pushed", IconDisabled = icon .. "Disabled",
        })
        gui.on_click(button, handler)
        return button
    end
    function build.scrollbar(parent, area) return create(parent, "Speed/VerticalScrollbar", area, {}) end
    return build
end

return builder

-- The list of the leaderboard. It scrolls, and a click on a line starts a race against the ghost.

local builder = require "games.mhk_4.ui.builder"
local gui = restomod.game.gui

local DRIVER_IMAGES, NOTHING = builder.DRIVER_IMAGES, builder.NOTHING
local YELLOW, WHITE = builder.YELLOW, builder.WHITE
local ROWS = 10

-- Makes the windows and returns a function that has to run for each picture.
return function(page, build, area)
    local owner = page.owner
    local frame = build.image(page.root, area, true, true)
    local lines, list, total = {}, nil, nil
    local first = 0 -- entries above the first line
    for i = 1, ROWS do
        local y = 0.02 + (i - 1) * 0.096
        local bottom = y + 0.096
        local area_of_line = {0.015, y, 0.91, bottom}
        lines[i] = {
            highlight = build.image(frame, area_of_line),
            rank = build.label(frame, {0.01, y, 0.115, bottom}, 18, "RightAligned"),
            image = build.image(frame, {0.13, y + 0.005, 0.19, bottom - 0.005}),
            name = build.label(frame, {0.205, y, 0.58, bottom}, 18),
            code = build.label(frame, {0.58, y, 0.75, bottom}, 18, "LeftAligned", "FFA0A0C0"),
            time = build.label(frame, {0.73, y, 0.905, bottom}, 18, "RightAligned"),
        }
        gui.set(lines[i].highlight, "Image", "set:Speed image:SemiTransparentBrush")
        gui.show(lines[i].highlight, false)
        -- A button only works in front of everything else, so it is invisible.
        lines[i].button = build.picture_button(frame, area_of_line, NOTHING, function() list.press(first + i) end)
    end
    local scrollbar = build.scrollbar(frame, {0.92, 0.02, 0.99, 0.98})
    for property, value in pairs {PageSize = ROWS, StepSize = 1, OverlapSize = 1} do
        gui.set(scrollbar, property, tostring(value))
    end
    local function scroll_to(position) gui.set(scrollbar, "ScrollPosition", ("%.2f"):format(position)) end
    -- 3 lines for a notch
    gui.on_wheel(frame, function(change) scroll_to(gui.scroll_position(scrollbar) - 1.5 * change) end)

    local function show(line, entry)
        gui.set_text(line.rank, entry and entry.rank .. "." or "")
        gui.set(line.image, "Image", entry and "set:PortraitsSmall image:" .. DRIVER_IMAGES[entry.driver] or NOTHING)
        gui.set_text(line.name, entry and entry.name or "")
        gui.set(line.name, "TextColours", builder.colours(entry and entry.is_ghost and YELLOW or WHITE))
        gui.set_text(line.code, entry and entry.code or "")
        gui.set_text(line.time, entry and entry.time or "")
    end

    -- Runs for each picture, but only what changed makes CEGUI draw a window again.
    return function()
        if list ~= owner.view.list then
            list, total = owner.view.list, nil
            scroll_to(0)
        end
        if total ~= (list.total or 0) then
            total = list.total or 0
            gui.set(scrollbar, "DocumentSize", tostring(total))
        end
        first = math.floor(gui.scroll_position(scrollbar) + 0.5)
        for i, line in ipairs(lines) do
            local entry = list.get(first + i)
            local is_ghost = entry and entry.is_ghost
            if line.entry ~= entry or line.is_ghost ~= is_ghost then
                line.entry, line.is_ghost = entry, is_ghost
                show(line, entry)
            end
            local is_hovered = entry ~= nil and gui.is_hovered(line.button)
            if line.is_hovered ~= is_hovered then
                line.is_hovered = is_hovered
                gui.show(line.highlight, is_hovered)
            end
        end
    end
end

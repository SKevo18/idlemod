-- The list of the players in the room and during the vote.

local builder = require "games.mhk_4.ui.builder"
local gui = restomod.game.gui

local DRIVER_IMAGES, NOTHING = builder.DRIVER_IMAGES, builder.NOTHING
local YELLOW, WHITE, colours = builder.YELLOW, builder.WHITE, builder.colours
local MAX_PLAYERS = 7

-- Makes a frame with the pictures and the names, and returns a function that shows the current view in it.
return function(page, build, area, last, portrait_width)
    local owner = page.owner
    local frame = build.image(page.root, area, true, true)
    local lines = {}
    for i = 1, MAX_PLAYERS do
        local y = 0.03 + (i - 1) * (last - 0.03) / MAX_PLAYERS
        local bottom = y + 0.92 * (last - 0.03) / MAX_PLAYERS
        lines[i] = {
            image = build.image(frame, {0.04, y, 0.04 + portrait_width, bottom}),
            name = build.label(frame, {0.07 + portrait_width, y, 0.68, bottom}, 18),
            detail = build.label(frame, {0.6, y, 0.96, bottom}, 18, "RightAligned"),
        }
    end
    local subtitle = build.label(frame, {0.04, last, 0.96, 0.98}, 26, "RightAligned", YELLOW)
    return function()
        for i, line in ipairs(lines) do
            local player = owner.view.players[i]
            local image = player and DRIVER_IMAGES[player.driver]
            gui.set(line.image, "Image", image and "set:PortraitsSmall image:" .. image or NOTHING)
            gui.set_text(line.name, player and player.name or "")
            gui.set(line.name, "TextColours", colours(player and player.is_own and YELLOW or WHITE))
            gui.set_text(line.detail, player and player.detail or "")
        end
        gui.set_text(subtitle, owner.view.subtitle or "")
    end
end

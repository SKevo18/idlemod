-- The page of the vote for the next track.

local builder = require "games.mhk_4.ui.builder"
local parts = require "games.mhk_4.ui.parts"
local add_players = require "mod.menu.players"
local gui = restomod.game.gui

local TRACK_IMAGES, NOTHING = builder.TRACK_IMAGES, builder.NOTHING
local YELLOW, WHITE, colours = builder.YELLOW, builder.WHITE, builder.colours

return function(page, build)
    local root, owner = page.root, page.owner
    local update_frame = parts.add_frame(page, build)
    local tracks = {}
    for i, image in ipairs(TRACK_IMAGES) do
        local x, y = 0.03 + (i - 1) % 3 * 0.2, 0.11 + math.floor((i - 1) / 3) * 0.255
        build.image(root, {x, y, x + 0.18, y + 0.2}, true, true)
        build.picture_button(root, {x + 0.008, y + 0.0107, x + 0.172, y + 0.1893}, "set:Tracks image:" .. image,
                             owner.press("track" .. i))
        tracks[i] = {
            mark = build.image(root, {x + 0.135, y + 0.14, x + 0.18, y + 0.2}),
            label = build.label(root, {x - 0.01, y + 0.202, x + 0.19, y + 0.245}, 18, "HorzCentred"),
        }
    end
    local update_players = add_players(page, build, {0.64, 0.11, 0.97, 0.565}, 0.85, 0.105)

    function page.update()
        update_frame()
        update_players()
        for i, track in ipairs(tracks) do
            local row = owner.row("track" .. i)
            gui.set_text(track.label, not row and "" or row.value and ("%s: %s"):format(row.label, row.value)
                                      or row.label)
            gui.set(track.label, "TextColours", colours(row and row.is_marked and YELLOW or WHITE))
            gui.set(track.mark, "Image", row and row.is_marked and "set:Speed image:IconHook" or NOTHING)
        end
    end
end

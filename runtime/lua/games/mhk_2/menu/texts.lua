-- Texts for the menu of Moorhuhn Kart 2, with the tags of the game, and their size.
local ffi = require "ffi"
local menu = require "games.mhk_2.menu"
local symbols = idlemod.game.symbols

local TITLE = "<font 30px_redoutline>%s</font>"

local get_drawer, set_font = idlemod.func(symbols.text_drawer), idlemod.func(symbols.set_font)
local save_style, restore_style = idlemod.func(symbols.save_style), idlemod.func(symbols.restore_style)
local measure_text = idlemod.func(symbols.measure_text)

local texts = {}

function texts.small(value, scale) return ("<scale %g>%s</scale>"):format(scale, value) end

-- The arrows of a chosen item go where the markers are, and get the size of the text.
function texts.small_item(value, scale) return ("<scale %g><marker> %s <marker></scale>"):format(scale, value) end

-- The width of a text at the size 1, in points.
function texts.width(value)
    local drawer, place = get_drawer(), ffi.new("float[4]")
    save_style(drawer)
    drawer.scale_x, drawer.scale_y = 1, 1
    set_font(drawer, "30px_white")
    measure_text(drawer, place, value)
    restore_style(drawer)
    return place[2] / menu.current().scale_x
end

-- The size for a text that has to fit into a width, at most the given one.
function texts.fit(value, size, width) return math.min(size, width / math.max(texts.width(value), 1)) end

function texts.heading(value) return TITLE:format(value) end

return texts

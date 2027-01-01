-- Texts over a race of Moorhuhn Kart 2, with the fonts that the game uses for its own numbers. Mods share this.
local ffi = require "ffi"
local geometry = require "lib.geometry"
local values = require "lib.values"
local mhk2 = restomod.game
local symbols, text = mhk2.symbols, mhk2.to_text

local hud = {LEFT = 0, RIGHT = 1, MIDDLE = 2}

local LINE = 52                -- the height of a line at the size 1
local FARTHEST = 150           -- names of karts that are further away are left out
local TAG_HEIGHT = 1.4         -- above the middle of the kart

local get_drawer = restomod.func(symbols.text_drawer)
local save_style, restore_style = restomod.func(symbols.save_style), restomod.func(symbols.restore_style)
local set_font, draw_text = restomod.func(symbols.set_font), restomod.func(symbols.draw_text)

local drawer, width, height

-- on_draw(function(width, height) ... end) runs while the game draws its numbers. The size is in pixels. Only then
-- write, write_news and nametag work.
local draw = restomod.event()
hud.on_draw = draw.add

-- x is in pixels: the left border, the right border or the middle of the text. y is its top.
function hud.write(value, x, y, size, align, font)
    set_font(drawer, font or "30px_white")
    drawer.align = align
    if align == hud.MIDDLE then x = x - width / 2 elseif align == hud.RIGHT then x = x - width end
    draw_text(drawer, ("<scale %.2f>%s</scale>"):format(size, text(value)), x, y)
end

-- Writes texts below each other in the upper middle, for news that the player can read while driving.
function hud.write_news(texts)
    for i, value in ipairs(texts) do hud.write(value, width / 2, (100 + i * 28) * height / 600, 0.6, hud.MIDDLE) end
end

-- Where the name of a kart belongs: x, y in pixels and the distance, or nil if the kart is behind the camera.
function hud.place_above(car)
    local view, projection = restomod.transforms()
    if not view then return end
    return geometry.project(view, projection, car.position[0], car.position[1] + TAG_HEIGHT, car.position[2])
end

function hud.nametag(value, x, y, distance)
    if distance >= FARTHEST then return end
    local size = values.clamp(6 / distance, 0.35, 0.6)
    hud.write(value, x, y - size * LINE * height / 600 / 2, size, hud.MIDDLE)
end

restomod.hook(symbols.draw_hud, function(original, game_hud)
    original(game_hud)
    drawer = get_drawer()
    width, height = restomod.screen()
    save_style(drawer)
    drawer.unit_x, drawer.unit_y = width / 800, height / 600
    draw.fire(width, height)
    drawer.unit_x, drawer.unit_y, drawer.align = 1, 1, hud.LEFT
    restore_style(drawer)
end)

return hud

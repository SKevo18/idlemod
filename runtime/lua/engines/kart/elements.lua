-- Texts, colors and other fields of the elements in the menus and the HUD, which come from Menu.ini and Overlay.ini.

local ffi = require "ffi"
local values = require "lib.values"
local game = restomod.game
local call = game.functions

local elements = {BLACK = 0x000000FF, RED = 0xFF0000FF} -- red, green, blue, alpha

-- Texts

-- The font has the letters of Western Europe.
function elements.to_font(text)
    return (text:gsub("[\194-\244][\128-\191]*", function(letter)
        local first, second = letter:byte(1, 2)
        return #letter == 2 and first <= 195 and string.char((first - 192) * 64 + second - 128) or "?"
    end))
end

-- The way back, for a text that the player typed in the game.
function elements.from_font(text)
    return (text:gsub("[\128-\255]", function(letter)
        local byte = letter:byte()
        return string.char(192 + math.floor(byte / 64), 128 + byte % 64)
    end))
end

-- Buttons and headlines are in capitals. The second byte of the small letters from à to þ is 32 higher.
function elements.capitals(text)
    return (text:upper():gsub("\195([\160-\182\184-\190])", function(byte)
        return "\195" .. string.char(byte:byte() - 32)
    end))
end

-- Sets a text that Menu.ini or Overlay.ini shows with [name].
local text_buffer = ffi.new("mhk_string")
function elements.set_text(overlay, name, text)
    text = elements.to_font(text)
    -- The game copies the text when it has no room for a reference count, and 255 in front of it says that.
    local buffer = ffi.new("char[?]", #text + 2)
    buffer[0] = -1
    ffi.copy(buffer + 1, text)
    text_buffer.text, text_buffer.length, text_buffer.capacity = buffer + 1, #text, #text
    call.set_text(overlay, game.to_name(name), text_buffer)
end
local set_text = elements.set_text

function elements.get_text(overlay, name) return game.text(call.get_text(overlay, game.to_name(name))) end
local get_text = elements.get_text

-- An element by its name in lower case, or nil.
local found = ffi.new("mhk_element_node *[1]")
function elements.element(overlay, name)
    call.find_element(overlay.elements, found, type(name) == "string" and game.to_name(name) or name)
    if found[0] ~= overlay.elements.none then return found[0].element end
end
local element = elements.element

function elements.show(overlay, name, visible)
    local part = element(overlay, name)
    if part then part.visible = visible and 1 or 0 end
    return part
end
local show = elements.show

function elements.set_color(overlay, name, color)
    local text = element(overlay, name)
    if text then text.color, text.current_color = color, color end
end

-- The name of the screen that the menu shows, such as "screen:mainmenu".
function elements.current(game_menu) return get_text(game_menu.overlay, "currentmenu") end

-- Puts a name above a kart, for a tag of {text, x, y, distance} or nil. The element shows the variable.
function elements.place_tag(overlay, name, variable, tag)
    local text = show(overlay, name, tag ~= nil)
    if not text or not tag then return end
    set_text(overlay, variable, tag.text)
    text.scale = values.clamp(60 / tag.distance, 0.25, 0.45)
    local width, height = restomod.screen()
    local x, y = math.floor(tag.x * 800 / width), math.floor(tag.y * 600 / height - 60 * text.scale)
    text.left, text.right, text.top, text.bottom = x - 150, x + 150, y, y + 40
end

return elements

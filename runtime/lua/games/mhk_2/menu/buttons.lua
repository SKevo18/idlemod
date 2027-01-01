-- Buttons in the pages of the game.
local ffi = require "ffi"
local menu = require "games.mhk_2.menu"
local mhk2 = restomod.game
local symbols = mhk2.symbols

local MAIN_PAGE = 0
local MAIN_BUTTON = 1                 -- the place of the new button in the main menu, from 0

local add_button, set_text = restomod.func(symbols.add_button), restomod.func(symbols.set_text)

local buttons = {}

local main_button

-- A new button in the main menu. A race has a menu of its own, for the pause and the results, which is not mhk2.menu().
function buttons.add_main_button(label, press) main_button = {label = label, press = press} end

local function insert_main_button(current)
    add_button(current, main_button.label, 0)
    -- The items only hold values, so they can change places as bytes.
    local last = tonumber(current.items_end - current.items) - 1
    local size = ffi.sizeof("mhk2_item")
    local old = ffi.new("uint8_t[?]", (last + 1) * size)
    ffi.copy(old, current.items, (last + 1) * size)
    ffi.copy(current.items + MAIN_BUTTON, old + last * size, size)
    ffi.copy(current.items + MAIN_BUTTON + 1, old + MAIN_BUTTON * size, (last - MAIN_BUTTON) * size)
    current.items[MAIN_BUTTON].y = current.items[MAIN_BUTTON - 1].y + 40
    for i = MAIN_BUTTON + 1, last do
        if current.items[i].kind == menu.BUTTON then current.items[i].y = current.items[i].y + 40 end
    end
end

local taken = {}                      -- by page

-- Takes over a button of the game on a page. label(menu) returns its text with tags, or nil while it stays as it is. If
-- it also returns true, the button only informs, and the player cannot choose it. press(menu) runs in place of what the
-- game does.
function buttons.take_button(number, item, label, press) taken[number] = {item = item, label = label, press = press} end

local function to_string(value)
    return ffi.string(value.capacity == 15 and value.text or value.address, value.length)
end

local function label_button(current)
    local button = taken[current.page]
    if not button then return end
    local label, only_informs = button.label(current)
    if not label or button.item >= current.items_end - current.items then return end
    current.items[button.item].kind = only_informs and menu.LABEL or menu.BUTTON
    if only_informs and current.selected == button.item then current.selected = 0 end
    local shown = current.items[button.item].text
    if to_string(shown) == label then return end
    local bytes = ffi.new("char[?]", #label + 1, label)
    local new = ffi.new("mhk2_string")
    new.address, new.length, new.capacity = bytes, #label, math.max(#label, 16) -- 15 would mean that the text is inside
    set_text(shown, new)
end

restomod.hook(symbols.set_page, function(original, current, number)
    original(current, number)
    if number == MAIN_PAGE and main_button and current == mhk2.menu() then insert_main_button(current) end
    label_button(current)
end)

-- The game knows its buttons by their number. So it gets the number that a button had before, or -1 for the button of a
-- mod. This is the real one until the game is done.
local selected, selected_page

local function press_button(current, press)
    if press and menu.is_pressed("menu select") then
        mhk2.play("MENU_click")
        press(current)
    end
    current.selected = -1
end

restomod.hook(symbols.navigate, function(original, current, seconds)
    original(current, seconds)
    selected, selected_page = current.selected, current.page
    local button = taken[current.page]
    local label, only_informs
    if button and button.item == selected then label, only_informs = button.label(current) end
    if current.page == MAIN_PAGE and main_button and current == mhk2.menu() then
        if selected == MAIN_BUTTON then
            press_button(current, main_button.press)
        elseif selected > MAIN_BUTTON then
            current.selected = selected - 1
        end
    elseif label then
        press_button(current, not only_informs and button.press or nil)
    else
        selected = nil
    end
end)

restomod.hook(symbols.update_menu, function(original, current, seconds)
    selected = nil
    local result = original(current, seconds)
    if selected and current.page == selected_page then current.selected = selected end
    label_button(current)
    return result
end)

return buttons

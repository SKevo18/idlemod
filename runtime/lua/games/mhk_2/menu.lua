-- Pages that mods add to the menu of Moorhuhn Kart 2, and buttons in the pages of the game. Mods share this, so there is
-- one owner of the hooks. All places are points of a picture with 800 x 600.
--
-- menu.page(definition) makes a page. The definition has these fields:
--   number        of the page, from 0x40 on. The game has pages up to 0x1C and leaves other numbers alone.
--   build(page, view)     fills the page with the functions of page below
--   back()        for Escape and for the button at the bottom
--   leave(menu)   goes to a page of the game when there is no view any more
--   code_row      the ID of a text input that only takes letters and digits, or nil
--   move(page, menu, before)      changes which item is chosen after the game did it, or nil
--
-- A view has the rows of online/rows.lua, which are lists of {id, label, value, press, change, type, erase}, a title and a key.
local ffi = require "ffi"
local mhk2 = idlemod.game
local symbols, text = mhk2.symbols, mhk2.to_text

local MAIN_PAGE = 0
local LABEL, BUTTON, LINE, CHOICE = 0, 1, 2, 3
local MAIN_BUTTON = 1                 -- the place of the new button in the main menu, from 0
local TITLE = "<font 30px_redoutline>%s</font>"
local CURSOR = "<scale 0.5 1.0>I</scale>"
local KEY = {back = 0x08, tab = 0x09, enter = 0x0D, escape = 0x1B, up = 0x26, down = 0x28}
local ENTER_TIME = 0.3                -- seconds. The Enter that starts or ends a text input does nothing else.

local menu = {LEFT = 0, MIDDLE = 2}

local set_page = idlemod.func(symbols.set_page)
local navigate = idlemod.func(symbols.navigate)
local clear_items = idlemod.func(symbols.clear_items)
local add_button = idlemod.func(symbols.add_button)
local draw_picture = idlemod.func(symbols.draw_picture)
local set_text = idlemod.func(symbols.set_text)
local get_drawer, set_font = idlemod.func(symbols.text_drawer), idlemod.func(symbols.set_font)
local save_style, restore_style = idlemod.func(symbols.save_style), idlemod.func(symbols.restore_style)
local measure_text = idlemod.func(symbols.measure_text)

menu.set_page = set_page
function menu.current() return ffi.cast("mhk2_menu *", mhk2.menu()) end
function menu.is_pressed(action) return mhk2.read_input(action) ~= 0 end
local is_pressed = menu.is_pressed

-- Texts ----------------------------------------------------------------------------------------------------------------

function menu.small(value, scale) return ("<scale %g>%s</scale>"):format(scale, value) end

-- The arrows of a chosen item go where the markers are, and get the size of the text.
function menu.small_item(value, scale) return ("<scale %g><marker> %s <marker></scale>"):format(scale, value) end

-- The width of a text at the size 1, in points.
function menu.width(value)
    local drawer, place = get_drawer(), ffi.new("float[4]")
    save_style(drawer)
    drawer.scale_x, drawer.scale_y = 1, 1
    set_font(drawer, "30px_white")
    measure_text(drawer, place, value)
    restore_style(drawer)
    return place[2] / menu.current().scale_x
end

-- The size for a text that has to fit into a width, at most the given one.
function menu.fit(value, size, width) return math.min(size, width / math.max(menu.width(value), 1)) end

function menu.heading(value) return TITLE:format(value) end

-- Pages ----------------------------------------------------------------------------------------------------------------

local page = {}
page.__index = page
local pages = {}                      -- by number

function menu.page(definition)
    pages[definition.number] = setmetatable(definition, page)
    return definition
end

-- Every item is made as a button in the middle first. x is the distance from the middle, or from the left border.
local function add(self, kind, value, x, y, align)
    local item = add_button(self.menu, value, y)
    item.kind, item.align, item.x = kind, align or menu.MIDDLE, x
    return item
end

function page:add_label(value, x, y, align) add(self, LABEL, value, x, y, align) end

function page:add_line(y, width) add(self, LINE, "", 0, y).width = width end

-- An item that the player can choose. A row with press and change is a button that also knows left and right.
function page:add_row(row, value, x, y)
    add(self, row.change and not row.press and CHOICE or BUTTON, value, x, y)
    self.rows[tonumber(self.menu.items_end - self.menu.items) - 1] = row
end

-- The value of a text input, with the cursor while the player types.
function page:value_of(row)
    local value = text(row.value or "")
    if self.editing == row.id then return value .. CURSOR end
    return value ~= "" and value or "-"
end

function page:add_picture(texture, x, y, width, height)
    if texture ~= nil then table.insert(self.pictures, {texture, x, y, width, height}) end
end

-- A click into this area chooses the row too.
function page:add_area(row, x, y, width, height) self.areas[row] = {x, y, width, height} end

function page:find_row(id)
    for _, row in ipairs(self.view.rows) do
        if row.id == id then return row end
    end
end

local function build(self, view)
    local current = menu.current()
    -- The same row stays chosen when something else on the page changes.
    local before = current.page == self.number and self.view and self.view.name == view.name and self.rows[current.selected]
    self.menu, self.view, self.is_old = current, view, false
    self.rows, self.pictures, self.areas = {}, {}, {}
    if self.editing and not self:find_row(self.editing) then
        self.editing = nil
        idlemod.focus(nil)
    end
    clear_items(ffi.cast("uint8_t *", current) + 0x130)
    self:build(view)
    self:add_line(538, 310)
    self:add_row({id = "back", press = self.back}, text(view.back), 0, 550)
    local title = text(view.title) .. (view.subtitle and "<br>" .. text(view.subtitle) or "")
    self:add_label(menu.heading(title), 30, 20, menu.LEFT)

    current.page, current.selected = self.number, 0
    while not self.rows[current.selected] do current.selected = current.selected + 1 end
    for item, row in pairs(self.rows) do
        if before and row.id == before.id then current.selected = item end
    end
end

-- Shows a view, or leaves the page if there is none.
function page:show(view)
    if not mhk2.in_menu() then return end
    local is_shown = menu.current().page == self.number
    if view then
        if not is_shown or not self.view or self.is_old or self.view.key ~= view.key then build(self, view) end
    elseif is_shown then
        self:close()
        self.leave(menu.current())
    end
end

-- Forgets the view, because the menu goes away.
function page:close()
    if self.editing then self:edit(nil) end
    self.view = nil
end

-- Input ----------------------------------------------------------------------------------------------------------------

local quiet_until = 0

-- Gives the keyboard to the text input with this ID, or back to the menu.
function page:edit(id)
    if self.editing == id then return end
    self.editing, self.is_old = id, true
    quiet_until = idlemod.time() + ENTER_TIME
    if not id then return idlemod.focus(nil) end
    idlemod.focus(function(event, value)
        local row = self.view and self:find_row(self.editing)
        if not row then return idlemod.focus(nil) end
        local is_code = row.id == self.code_row
        if event == "char" then
            if not is_code and not value:find("%c") then row.type(value) end
        elseif value == KEY.back then
            row.erase()
        elseif value == KEY.enter and idlemod.time() < quiet_until then
            return
        elseif value == KEY.enter or value == KEY.escape or value == KEY.tab or value == KEY.up or value == KEY.down then
            mhk2.play("MENU_click")
            self:edit(nil)
        elseif is_code and (value >= 0x30 and value <= 0x39 or value >= 0x41 and value <= 0x5A) then
            row.type(string.char(value)) -- on many keyboards the digits need Shift, but a code only has digits and letters
        end
    end)
end

local function use(self, current, row)
    if row.press then
        mhk2.play("MENU_click")
        row.press()
    elseif row.type then
        mhk2.play("MENU_click")
        self:edit(row.id)
    elseif row.change and current.arrow > 0 then
        mhk2.play("MENU_toggle")
        current.keep_arrow = true
        row.change(current.arrow == 1 and -1 or 1)
    end
end

local function choose_area(self, current)
    if current.mouse_time <= 0 then return end
    local x, y = mhk2.read_input("menu mouse x") / current.scale_x, mhk2.read_input("menu mouse y") / current.scale_y
    for item, row in pairs(self.rows) do
        local area = self.areas[row]
        if area and x >= area[1] and x < area[1] + area[3] and y >= area[2] and y < area[2] + area[4] then
            current.selected = item
        end
    end
end

local function update(self, current, seconds)
    local before = current.selected
    navigate(current, seconds)
    if self.move then self:move(current, before) end
    choose_area(self, current)
    if idlemod.time() < quiet_until then return end
    local row = self.rows[current.selected]
    if is_pressed("menu select") then
        if self.editing then self:edit(nil) end
        if row then use(self, current, row) end
    elseif is_pressed("menu back") then
        mhk2.play("MENU_click")
        self.back()
    elseif row and row.change then
        local by = is_pressed("menu left") and -1 or is_pressed("menu right") and 1 or 0
        if by ~= 0 then
            mhk2.play("MENU_toggle")
            row.change(by)
        end
    end
end

-- Buttons in the pages of the game -------------------------------------------------------------------------------------

local main_button

-- A new button in the main menu. A race has a menu of its own, for the pause and the results, which is not mhk2.menu().
function menu.add_main_button(label, press) main_button = {label = label, press = press} end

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
        if current.items[i].kind == BUTTON then current.items[i].y = current.items[i].y + 40 end
    end
end

local taken = {}                      -- by page

-- Takes over a button of the game on a page. label(menu) returns its text with tags, or nil while it stays as it is, and
-- press(menu) runs in place of what the game does.
function menu.take_button(number, item, label, press) taken[number] = {item = item, label = label, press = press} end

local function to_string(value) return ffi.string(value.capacity == 15 and value.text or value.address, value.length) end

local function label_button(current)
    local button = taken[current.page]
    local label = button and button.label(current)
    if not label or button.item >= current.items_end - current.items then return end
    local shown = current.items[button.item].text
    if to_string(shown) == label then return end
    local bytes = ffi.new("char[?]", #label + 1, label)
    local new = ffi.new("mhk2_string")
    new.address, new.length, new.capacity = bytes, #label, math.max(#label, 16) -- 15 would mean that the text is inside
    set_text(shown, new)
end

-- Hooks ----------------------------------------------------------------------------------------------------------------

idlemod.hook(symbols.set_page, function(original, current, number)
    original(current, number)
    if number == MAIN_PAGE and main_button and current == mhk2.menu() then insert_main_button(current) end
    label_button(current)
end)

-- The game knows its buttons by their number. So it gets the number that a button had before, or -1 for the button of a
-- mod. This is the real one until the game is done.
local selected, selected_page

local function press_button(current, press)
    if is_pressed("menu select") then
        mhk2.play("MENU_click")
        press(current)
    end
    current.selected = -1
end

idlemod.hook(symbols.navigate, function(original, current, seconds)
    original(current, seconds)
    selected, selected_page = current.selected, current.page
    local button = taken[current.page]
    if current.page == MAIN_PAGE and main_button and current == mhk2.menu() then
        if selected == MAIN_BUTTON then
            press_button(current, main_button.press)
        elseif selected > MAIN_BUTTON then
            current.selected = selected - 1
        end
    elseif button and button.item == selected and button.label(current) then
        press_button(current, button.press)
    else
        selected = nil
    end
end)

idlemod.hook(symbols.update_menu, function(original, current, seconds)
    selected = nil
    local result = original(current, seconds)
    if selected and current.page == selected_page then current.selected = selected end
    label_button(current)
    local own = pages[current.page]
    if own and own.view then update(own, current, seconds) end
    return result
end)

local WHOLE = ffi.new("float[4]", {0, 0, 1, 1})
idlemod.hook(symbols.draw_items, function(original, current)
    original(current)
    local own = pages[current.page]
    if not own or not own.view then return end
    local place = ffi.new("float[4]")
    for _, picture in ipairs(own.pictures) do
        place[0], place[2] = picture[2] * current.scale_x, picture[4] * current.scale_x
        place[1], place[3] = picture[3] * current.scale_y, picture[5] * current.scale_y
        draw_picture(picture[1].picture, place, WHOLE, 1, 1, 1, 1, 1)
    end
end)

return menu

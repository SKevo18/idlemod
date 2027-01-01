-- Pages that mods add to the menu of Moorhuhn Kart 2.
--
-- pages.add(definition) makes a page. The definition has these fields:
--   number        of the page, from 0x40 on. The game has pages up to 0x1C and leaves other numbers alone.
--   build(page, view)     fills the page with the functions of page below
--   back()        for Escape and for the button at the bottom
--   leave(menu)   goes to a page of the game when there is no view any more
--   code_row      the ID of a text input that only takes letters and digits, or nil
--   move(page, menu, before)      changes which item is chosen after the game did it, or nil
--
-- A view has a title, a key and the rows of online/rows.lua, which are lists of {id, label, value, press, change, type,
-- erase}.
local ffi = require "ffi"
local menu = require "games.mhk_2.menu"
local texts = require "games.mhk_2.menu.texts"
local input = require "games.mhk_2.menu.input"
require "games.mhk_2.menu.buttons" -- its hook for update_menu has to be there before the one of this file
local mhk2 = restomod.game
local symbols, text = mhk2.symbols, mhk2.to_text

local CURSOR = "<scale 0.5 1.0>I</scale>"

local clear_items, add_button = restomod.func(symbols.clear_items), restomod.func(symbols.add_button)
local draw_picture = restomod.func(symbols.draw_picture)

local pages = {}

local page = {}
page.__index = page
page.edit = input.edit
local by_number = {}

function pages.add(definition)
    by_number[definition.number] = setmetatable(definition, page)
    return definition
end

-- Every item is made as a button in the middle first. x is the distance from the middle, or from the left border.
local function add(self, kind, value, x, y, align)
    local item = add_button(self.menu, value, y)
    item.kind, item.align, item.x = kind, align or menu.MIDDLE, x
    return item
end

function page:add_label(value, x, y, align) add(self, menu.LABEL, value, x, y, align) end

function page:add_line(y, width) add(self, menu.LINE, "", 0, y).width = width end

-- An item that the player can choose. A row with press and change is a button that also knows left and right.
function page:add_row(row, value, x, y)
    add(self, row.change and not row.press and menu.CHOICE or menu.BUTTON, value, x, y)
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
    local before = current.page == self.number and self.view and self.view.name == view.name and
                   self.rows[current.selected]
    self.menu, self.view, self.is_old = current, view, false
    self.rows, self.pictures, self.areas = {}, {}, {}
    if self.editing and not self:find_row(self.editing) then
        self.editing = nil
        restomod.focus(nil)
    end
    clear_items(ffi.cast("uint8_t *", current) + 0x130)
    self:build(view)
    self:add_line(538, 310)
    self:add_row({id = "back", press = self.back}, text(view.back), 0, 550)
    local title = text(view.title) .. (view.subtitle and "<br>" .. text(view.subtitle) or "")
    self:add_label(texts.heading(title), 30, 20, menu.LEFT)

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

restomod.hook(symbols.update_menu, function(original, current, seconds)
    local result = original(current, seconds)
    local own = by_number[current.page]
    if own and own.view then input.update(own, current, seconds) end
    return result
end)

local WHOLE = ffi.new("float[4]", {0, 0, 1, 1})
restomod.hook(symbols.draw_items, function(original, current)
    original(current)
    local own = by_number[current.page]
    if not own or not own.view then return end
    local place = ffi.new("float[4]")
    for _, picture in ipairs(own.pictures) do
        place[0], place[2] = picture[2] * current.scale_x, picture[4] * current.scale_x
        place[1], place[3] = picture[3] * current.scale_y, picture[5] * current.scale_y
        draw_picture(picture[1].picture, place, WHOLE, 1, 1, 1, 1, 1)
    end
end)

return pages

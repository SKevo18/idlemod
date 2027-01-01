-- What the player does on a page of a mod, with the keyboard and the mouse.
local menu = require "games.mhk_2.menu"
local mhk2 = restomod.game

local KEY = {back = 0x08, tab = 0x09, enter = 0x0D, escape = 0x1B, up = 0x26, down = 0x28}
local ENTER_TIME = 0.3                -- seconds. The Enter that starts or ends a text input does nothing else.

local navigate = restomod.func(mhk2.symbols.navigate)

local input = {}

local quiet_until = 0

-- Gives the keyboard to the text input with this ID, or back to the menu.
function input.edit(self, id)
    if self.editing == id then return end
    self.editing, self.is_old = id, true
    quiet_until = restomod.time() + ENTER_TIME
    if not id then return restomod.focus(nil) end
    restomod.focus(function(event, value)
        local row = self.view and self:find_row(self.editing)
        if not row then return restomod.focus(nil) end
        local is_code = row.id == self.code_row
        if event == "char" then
            if not is_code and not value:find("%c") then row.type(value) end
        elseif value == KEY.back then
            row.erase()
        elseif value == KEY.enter and restomod.time() < quiet_until then
            return
        elseif value == KEY.enter or value == KEY.escape or value == KEY.tab or value == KEY.up or
               value == KEY.down then
            mhk2.play("MENU_click")
            self:edit(nil)
        elseif is_code and (value >= 0x30 and value <= 0x39 or value >= 0x41 and value <= 0x5A) then
            -- On many keyboards the digits need Shift, but a code only has digits and letters.
            row.type(string.char(value))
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

function input.update(self, current, seconds)
    local before = current.selected
    navigate(current, seconds)
    if self.move then self:move(current, before) end
    choose_area(self, current)
    if restomod.time() < quiet_until then return end
    local row = self.rows[current.selected]
    if menu.is_pressed("menu select") then
        if self.editing then self:edit(nil) end
        if row then use(self, current, row) end
    elseif menu.is_pressed("menu back") then
        mhk2.play("MENU_click")
        self.back()
    elseif row and row.change then
        local by = menu.is_pressed("menu left") and -1 or menu.is_pressed("menu right") and 1 or 0
        if by ~= 0 then
            mhk2.play("MENU_toggle")
            row.change(by)
        end
    end
end

return input

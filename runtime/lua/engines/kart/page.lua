-- Screens of mods in the menu of a Moorhuhn Kart game, for mods that add the elements to Menu.ini with a gopatch.
--
-- A page has rows for buttons, choices and texts, and a button for going back. The prefix is in the names of its
-- elements and in the actions "prefix:press:row", "prefix:less:row" and "prefix:more:row". The options are:
--
--   screen, prefix, parent     names in lower case. The parent is the screen for going back to.
--   count                      can be left out. The number of rows with elements, otherwise 6. The element after
--                              them is the button for going back.
--   back()                     the button for going back, or Escape
--   command(action, number)    an action of the prefix. The button for going back never comes here.
--   choose(name, before)       can be left out. The player chose an element that is no row. Gives the name of the
--                              element to choose for it, or nil for the first one.
--   first()                    can be left out. The name of the first element, or nil for the first row.

local elements = require "engines.kart.elements"
local game = restomod.game
local call = game.functions
local set_text, element, show = elements.set_text, elements.element, elements.show

local ROWS = 6
-- Longer texts of a row use the element with smaller letters, and those shrink for texts that are too long for it.
local ROW_LETTERS, LONG_LETTERS, LONG_SCALE = 19, 33, 0.3
local KEY = {backspace = 0x08, enter = 0x0D, escape = 0x1B, up = 0x26, down = 0x28}

local Page = {}
Page.__index = Page

function Page:row_name(number) return self.box .. number end

-- Below the mouse, the arrows of a row can be chosen instead of the row.
function Page:row_of(name)
    return tonumber(name and (name:match(self.row_patterns[1]) or name:match(self.row_patterns[2])))
end

function Page:can_use(number)
    local row = self.content.rows[number]
    return number == self.last or row ~= nil and (row.press or row.change or row.type) ~= nil
end

-- The next row that can be used.
function Page:next_row(number, by)
    repeat number = (number - 1 + by) % self.last + 1 until self:can_use(number)
    return self:row_name(number)
end

-- The arrow keys go from each row to the next one, also if that one is hidden.
function Page:to_usable(name)
    local options = self.options
    local row = self:row_of(name)
    if row and self:can_use(row) then return name end
    local other = not row and options.choose and options.choose(name, self.shown)
    if other then return other end
    local first = options.first and options.first()
    if first then return first end
    local before = self:row_of(self.shown)
    if row and before then return self:next_row(row, row == before % self.last + 1 and 1 or -1) end
    return self:next_row(self.last, 1)
end

function Page:fill_row(overlay, number, row)
    local prefix = self.options.prefix
    local usable = row and (row.press or row.change or row.type)
    show(overlay, self:row_name(number), usable)
    local text = elements.capitals(row and row.value and row.label .. ": " .. row.value or row and row.label or "")
    if row and row.type and self:row_of(self.shown) == number then text = text .. "_" end
    local letters = #elements.to_font(text)
    local is_long, long = letters > ROW_LETTERS, element(overlay, self.long_name .. number .. ":long")
    if long then long.scale = LONG_SCALE * math.min(1, LONG_LETTERS / letters) end
    set_text(overlay, prefix .. "row" .. number, is_long and "" or text)
    set_text(overlay, prefix .. "long" .. number, is_long and text or "")
    for _, side in ipairs {"back", "next"} do show(overlay, self.arrows:format(side) .. number, row and row.change) end
end

function Page:is_open(game_menu) return elements.current(game_menu) == self.screen end

function Page:go(game_menu, to)
    restomod.focus(nil)
    self.shown_key, self.shown = nil, nil
    call.menu_command(game_menu, game.to_name("go:screen:" .. to))
end

function Page:select(name) call.select(game.menu().overlay, game.to_name(name)) end

-- The game has functions on letters, so a row for text takes the keyboard while it is chosen.
function Page:type(event, value)
    local number = self:row_of(self.shown)
    local row = self.content and number and self.content.rows[number]
    if not game.menu() or not row or not row.type then return restomod.focus(nil) end
    if event == "char" then
        if not value:find("%c") then row.type(value) end
    elseif value == KEY.backspace then row.erase()
    elseif value == KEY.up then self:select(self:next_row(number, -1))
    elseif value == KEY.down or value == KEY.enter then self:select(self:next_row(number, 1))
    elseif value == KEY.escape then self.options.back()
    end
end

-- Shows {name, title, help, message, back, rows}, once for each picture, or goes back to the parent with nil. The key
-- changes with everything that can be seen, and fill(overlay, name of the chosen element) sets what is no row.
function Page:show(new_content, key, fill)
    local options = self.options
    local game_menu = game.menu()
    if not game_menu then return end
    local is_new = not self.content or not new_content or self.content.name ~= new_content.name
    self.content = new_content
    local content = new_content
    if not content then
        if self:is_open(game_menu) then self:go(game_menu, options.parent) end
        return
    end
    if not self:is_open(game_menu) then self:go(game_menu, options.screen) end

    local overlay = game_menu.overlay
    local chosen = elements.get_text(overlay, "selection")
    if is_new then self.shown = nil end
    local target
    if is_new then
        target = options.first and options.first() or self:next_row(self.last, 1)
    else
        target = self:to_usable(chosen)
    end
    if target ~= chosen then self:select(target) end
    if key ~= self.shown_key or target ~= self.shown then
        self.shown_key, self.shown = key, target
        set_text(overlay, options.prefix .. "title", elements.capitals(content.title))
        set_text(overlay, options.prefix .. "help", content.help)
        set_text(overlay, options.prefix .. "message", content.message or "")
        for number = 1, self.last - 1 do self:fill_row(overlay, number, content.rows[number]) end
        self:fill_row(overlay, self.last, {label = content.back, press = options.back})
        fill(overlay, target)
    end
    local row = content.rows[self:row_of(target) or 0]
    restomod.focus(row and row.type and self.on_text_key or nil)
end

-- For when a track takes the place of the menu.
function Page:close()
    restomod.focus(nil)
    self.content, self.shown_key, self.shown = nil, nil, nil
end

-- Each page has its own hooks, so a mod that does not load takes back only its own ones.
local function add_hooks(page)
    local options = page.options
    restomod.hook(game.symbols.functions.menu_command, function(original, game_menu, command)
        local owner, action, number = game.text(command):match("^(%a+):(%a+):?(%d*)$")
        if owner ~= options.prefix then return original(game_menu, command) end
        number = tonumber(number)
        if action == "press" and number == page.last then options.back() else options.command(action, number) end
    end)

    -- The game also finds hidden elements below the mouse, so this makes them narrow until it finds another one.
    restomod.hook(game.symbols.functions.element_at, function(original, overlay, x, y)
        local name, hidden = original(overlay, x, y), {}
        while page.content and name.text.length > 0 do
            local below = element(overlay, name)
            if not below or below.visible ~= 0 then break end
            hidden[#hidden + 1] = {below, below.right}
            below.right = -1
            name = original(overlay, x, y)
        end
        for _, narrow in ipairs(hidden) do narrow[1].right = narrow[2] end
        return name
    end)

    -- Escape opens a popup in the other menus.
    restomod.hook(game.symbols.functions.open_popup, function(original, game_menu, popup)
        if page.content and page:is_open(game_menu) then return options.back() end
        original(game_menu, popup)
    end)
end

return function(options)
    local prefix = options.prefix
    local box = "menu:popup:box:" .. prefix
    local page = setmetatable({
        options = options,
        last = (options.count or ROWS) + 1, -- the number of the button for going back
        content = nil,                  -- what the screen shows now, or nil
        shown_key = nil, shown = nil,   -- the key and the name of the chosen element at that time
        screen = "screen:" .. options.screen,
        box = box, arrows = "menu:buttonsmall:%s:" .. prefix, long_name = "menu:popup:text:" .. prefix,
        row_patterns = {"^" .. box .. "(%d)$", "^menu:buttonsmall:%a+:" .. prefix .. "(%d)$"},
    }, Page)
    function page.on_text_key(event, value) page:type(event, value) end
    add_hooks(page)
    return page
end

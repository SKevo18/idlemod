-- Screens of mods in the menu of a Moorhuhn Kart game, for mods that add the elements to Menu.ini with a gopatch.
local ffi = require "ffi"
local game = idlemod.game
local call = game.functions

-- Longer texts of a row use the element with smaller letters, and those shrink for texts that are too long for it.
local ROW_LETTERS, LONG_LETTERS, LONG_SCALE = 19, 33, 0.3
local KEY = {backspace = 0x08, enter = 0x0D, escape = 0x1B, up = 0x26, down = 0x28}

local kart_menu = {BLACK = 0x000000FF, RED = 0xFF0000FF} -- red, green, blue, alpha

-- Texts

-- The font has the letters of Western Europe.
local function to_font(text)
    return (text:gsub("[\194-\244][\128-\191]*", function(letter)
        local first, second = letter:byte(1, 2)
        return #letter == 2 and first <= 195 and string.char((first - 192) * 64 + second - 128) or "?"
    end))
end

-- Buttons and headlines are in capitals. The second byte of the small letters from à to þ is 32 higher.
function kart_menu.capitals(text)
    return (text:upper():gsub("\195([\160-\182\184-\190])", function(byte) return "\195" .. string.char(byte:byte() - 32) end))
end
local capitals = kart_menu.capitals

-- Sets a text that Menu.ini or Overlay.ini shows with [name].
local text_buffer = ffi.new("mhk_string")
function kart_menu.set_text(overlay, name, text)
    text = to_font(text)
    -- The game copies the text when it has no room for a reference count, and 255 in front of it says that.
    local buffer = ffi.new("char[?]", #text + 2)
    buffer[0] = -1
    ffi.copy(buffer + 1, text)
    text_buffer.text, text_buffer.length, text_buffer.capacity = buffer + 1, #text, #text
    call.set_text(overlay, game.to_name(name), text_buffer)
end
local set_text = kart_menu.set_text

function kart_menu.get_text(overlay, name) return game.text(call.get_text(overlay, game.to_name(name))) end
local get_text = kart_menu.get_text

-- An element by its name in lower case, or nil.
local found = ffi.new("mhk_element_node *[1]")
function kart_menu.element(overlay, name)
    call.find_element(overlay.elements, found, type(name) == "string" and game.to_name(name) or name)
    if found[0] ~= overlay.elements.none then return found[0].element end
end
local element = kart_menu.element

function kart_menu.show(overlay, name, visible)
    local part = element(overlay, name)
    if part then part.visible = visible and 1 or 0 end
    return part
end
local show = kart_menu.show

function kart_menu.set_color(overlay, name, color)
    local text = element(overlay, name)
    if text then text.color, text.current_color = color, color end
end

-- The name of the screen that the menu shows, such as "screen:mainmenu".
function kart_menu.current(game_menu) return get_text(game_menu.overlay, "currentmenu") end

-- Puts a name above a kart, for a tag of {text, x, y, distance} or nil. The element shows the variable.
function kart_menu.place_tag(overlay, name, variable, tag)
    local text = show(overlay, name, tag ~= nil)
    if not text or not tag then return end
    set_text(overlay, variable, tag.text)
    text.scale = math.max(0.25, math.min(0.45, 60 / tag.distance))
    local width, height = idlemod.screen()
    local x, y = math.floor(tag.x * 800 / width), math.floor(tag.y * 600 / height - 60 * text.scale)
    text.left, text.right, text.top, text.bottom = x - 150, x + 150, y, y + 40
end

-- Screens

-- A screen with six rows for buttons, choices and texts, and a button for going back. The prefix is in the names of its
-- elements and in the actions "prefix:press:row", "prefix:less:row" and "prefix:more:row". The options are:
--
--   screen, prefix, parent     names in lower case. The parent is the screen for going back to.
--   back()                     the button for going back, or Escape
--   command(action, number)    an action of the prefix. Row 7 never comes here, because it is the button for going back.
--   choose(name, before)       can be left out. The player chose an element that is no row. Gives the name of the element
--                              to choose for it, or nil for the first one.
--   first()                    can be left out. The name of the first element, or nil for the first row.
local ROWS, BACK = 6, 7

function kart_menu.page(options)
    local page, prefix = {}, options.prefix
    local content                   -- what the screen shows now, or nil
    local shown_key, shown          -- the name of the chosen element
    local screen = "screen:" .. options.screen
    local box, arrows = "menu:popup:box:" .. prefix, "menu:buttonsmall:%s:" .. prefix
    local long_name = "menu:popup:text:" .. prefix
    local row_patterns = {"^" .. box .. "(%d)$", "^menu:buttonsmall:%a+:" .. prefix .. "(%d)$"}

    function page.row_name(number) return box .. number end
    local row_name = page.row_name

    -- Below the mouse, the arrows of a row can be chosen instead of the row.
    local function row_of(name)
        return tonumber(name and (name:match(row_patterns[1]) or name:match(row_patterns[2])))
    end

    local function can_use(number)
        local row = content.rows[number]
        return number == BACK or row ~= nil and (row.press or row.change or row.type) ~= nil
    end

    -- The next row that can be used.
    local function next_row(number, by)
        repeat number = (number - 1 + by) % BACK + 1 until can_use(number)
        return row_name(number)
    end

    -- The arrow keys go from each row to the next one, also if that one is hidden.
    local function to_usable(name)
        local row = row_of(name)
        if row and can_use(row) then return name end
        local other = not row and options.choose and options.choose(name, shown)
        if other then return other end
        local first = options.first and options.first()
        if first then return first end
        local before = row_of(shown)
        if row and before then return next_row(row, row == before % BACK + 1 and 1 or -1) end
        return next_row(BACK, 1)
    end

    local function fill_row(overlay, number, row)
        local usable = row and (row.press or row.change or row.type)
        show(overlay, row_name(number), usable)
        local text = capitals(row and row.value and row.label .. ": " .. row.value or row and row.label or "")
        if row and row.type and row_of(shown) == number then text = text .. "_" end
        local letters = #to_font(text)
        local is_long, long = letters > ROW_LETTERS, element(overlay, long_name .. number .. ":long")
        if long then long.scale = LONG_SCALE * math.min(1, LONG_LETTERS / letters) end
        set_text(overlay, prefix .. "row" .. number, is_long and "" or text)
        set_text(overlay, prefix .. "long" .. number, is_long and text or "")
        for _, side in ipairs {"back", "next"} do show(overlay, arrows:format(side) .. number, row and row.change) end
    end

    local function is_open(game_menu) return kart_menu.current(game_menu) == screen end

    local function go(game_menu, to)
        idlemod.focus(nil)
        shown_key, shown = nil, nil
        call.menu_command(game_menu, game.to_name("go:screen:" .. to))
    end

    function page.select(name) call.select(game.menu().overlay, game.to_name(name)) end

    -- The game has functions on letters, so a row for text takes the keyboard while it is chosen.
    local function on_text_key(event, value)
        local number = row_of(shown)
        local row = content and number and content.rows[number]
        if not game.menu() or not row or not row.type then return idlemod.focus(nil) end
        if event == "char" then
            if not value:find("%c") then row.type(value) end
        elseif value == KEY.backspace then row.erase()
        elseif value == KEY.up then page.select(next_row(number, -1))
        elseif value == KEY.down or value == KEY.enter then page.select(next_row(number, 1))
        elseif value == KEY.escape then options.back()
        end
    end

    -- Shows {name, title, help, message, back, rows}, once for each picture, or goes back to the parent with nil. The key
    -- changes with everything that can be seen, and fill(overlay, name of the chosen element) sets what is no row.
    function page.show(new_content, key, fill)
        local game_menu = game.menu()
        if not game_menu then return end
        local is_new = not content or not new_content or content.name ~= new_content.name
        content = new_content
        if not content then
            if is_open(game_menu) then go(game_menu, options.parent) end
            return
        end
        if not is_open(game_menu) then go(game_menu, options.screen) end

        local overlay = game_menu.overlay
        local chosen = get_text(overlay, "selection")
        if is_new then shown = nil end
        local target = is_new and (options.first and options.first() or next_row(BACK, 1)) or to_usable(chosen)
        if target ~= chosen then page.select(target) end
        if key ~= shown_key or target ~= shown then
            shown_key, shown = key, target
            set_text(overlay, prefix .. "title", capitals(content.title))
            set_text(overlay, prefix .. "help", content.help)
            set_text(overlay, prefix .. "message", content.message or "")
            for number = 1, ROWS do fill_row(overlay, number, content.rows[number]) end
            fill_row(overlay, BACK, {label = content.back, press = options.back})
            fill(overlay, target)
        end
        local row = content.rows[row_of(target) or 0]
        idlemod.focus(row and row.type and on_text_key or nil)
    end

    -- For when a track takes the place of the menu.
    function page.close()
        idlemod.focus(nil)
        content, shown_key, shown = nil, nil, nil
    end

    -- Each page has its own hooks, so a mod that does not load takes back only its own ones.
    idlemod.hook(game.symbols.functions.menu_command, function(original, game_menu, command)
        local owner, action, number = game.text(command):match("^(%a+):(%a+):?(%d*)$")
        if owner ~= prefix then return original(game_menu, command) end
        number = tonumber(number)
        if action == "press" and number == BACK then options.back() else options.command(action, number) end
    end)

    -- The game also finds hidden elements below the mouse, so this makes them narrow until it finds another one.
    idlemod.hook(game.symbols.functions.element_at, function(original, overlay, x, y)
        local name, hidden = original(overlay, x, y), {}
        while content and name.text.length > 0 do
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
    idlemod.hook(game.symbols.functions.open_popup, function(original, game_menu, popup)
        if content and is_open(game_menu) then return options.back() end
        original(game_menu, popup)
    end)

    return page
end

return kart_menu

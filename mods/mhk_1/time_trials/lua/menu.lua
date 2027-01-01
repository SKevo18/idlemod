-- Shows the view of the ghosts module with the menu of the game. mod.gopatch adds the elements to Menu.ini.
local ghosts = require "online.ghosts"
local elements = require "engines.kart.elements"
local letters = require("lib.text").letters
local new_page = require "engines.kart.page"
local game = restomod.game
local set_text, show = elements.set_text, elements.show
local BLACK, RED = elements.BLACK, elements.RED

local GRAY = 0x4D4D4DFF         -- as in mod.gopatch
local ROWS = 7                  -- of the page in mod.gopatch
local LINES = 10                -- of the leaderboard in mod.gopatch
-- About how wide the letters of the font are in pixels at the scale 1. A name that is too long for the space in front
-- of the codes gets smaller letters.
local NARROW, NORMAL, WIDE = 18, 31, 42
local BASELINE = 54             -- how far below its top a letter stands, at the scale 1
local NAME_SCALE, NAME_WIDTH = 0.33, 168

local menu = {}
local view                      -- what the screen shows now, or nil
local list, offset = nil, 0     -- the entries above the first line

local function line_name(line) return "menu:ghlist:name" .. line end
local function line_of(name) return tonumber(name and name:match("^menu:ghlist:name(%d+)$")) end

-- How many lines have an entry, also one that still loads.
local function used_lines() return math.min(LINES, (list and list.total or 0) - offset) end

local function scroll(by)
    offset = math.max(0, math.min(offset + by, (list and list.total or 0) - LINES))
end

local function set_name(overlay, line, text)
    set_text(overlay, "ghname" .. line, text)
    local _, narrow = text:gsub("[iIl1.,:;!' ]", "")
    local _, wide = text:gsub("[MWmw%%@]", "")
    local width = narrow * NARROW + wide * WIDE + (letters(text) - narrow - wide) * NORMAL
    local name = elements.element(overlay, line_name(line))
    local detail = elements.element(overlay, "menu:ghlist:detail" .. line)
    if not name or not detail then return end
    name.scale = math.min(NAME_SCALE, NAME_WIDTH / width)
    -- Smaller letters stand on the same line as the time.
    name.top = detail.top + math.floor((NAME_SCALE - name.scale) * BASELINE + 0.5)
end

local function fill(overlay, chosen)
    local chosen_line, total, entry = line_of(chosen), list.total or 0, nil
    for line = 1, LINES do
        local is_used = line <= used_lines()
        local value = is_used and list.get(offset + line) or nil
        show(overlay, line_name(line), is_used)
        set_name(overlay, line, value and ("%d. %s"):format(value.rank, value.name) or "...")
        set_text(overlay, "ghcode" .. line, value and "#" .. value.code or "")
        set_text(overlay, "ghdetail" .. line, value and value.time or "")
        for _, name in ipairs {line_name(line), "menu:ghlist:detail" .. line} do
            elements.set_color(overlay, name, line == chosen_line and RED or BLACK)
        end
        elements.set_color(overlay, "menu:ghlist:code:" .. line, line == chosen_line and RED or GRAY)
        if line == chosen_line then entry = value end
    end
    for _, arrow in ipairs {"menu:buttonsmall:back:ghlist", "menu:buttonsmall:next:ghlist"} do
        show(overlay, arrow, total > LINES)
    end
    set_text(overlay, "ghpages", total > 0 and ("%d - %d / %d"):format(offset + 1, offset + used_lines(), total) or "")
    if entry then
        set_text(overlay, "ghhelp", ("%s, %s (%s): Gegen diesen Geist fahren"):format(
            entry.name, game.drivers[entry.driver], entry.code))
    end
end

local page

-- Opens the leaderboard of the track that the menu shows. The main menu has a button for it too.
local function open()
    page.options.parent = elements.current(game.menu()) == "screen:mainmenu" and "mainmenu" or "track"
    local name = elements.get_text(game.menu().overlay, "menu:switch:track")
    local track = tonumber(name:match("track:(%d+)$"))
    ghosts.open(track and game.track_names[track] and track or nil)
end

page = new_page {
    screen = "ghosts", prefix = "gh", parent = "track", count = ROWS,
    back = ghosts.back,
    -- The numbers are rows, or lines with the action "line". Row 0 is the leaderboard.
    command = function(action, number)
        if action == "open" then return open() end
        if not view then return end
        local row = view.rows[number]
        if action == "line" then
            list.press(offset + number)
        elseif action == "press" then
            if row and row.press then row.press() end
        else
            local by = action == "less" and -1 or 1
            if number == 0 then scroll(by * LINES)
            elseif row and row.change then row.change(by)
            elseif action == "more" and used_lines() > 0 then page:select(line_name(1)) -- the list is at the right side
            end
        end
    end,
    -- "more" is what is above the first and below the last line.
    choose = function(name, before)
        local line = line_of(name)
        if line and line <= used_lines() then return name end
        if name:find("^menu:buttonsmall:%a+:ghlist$") and (list.total or 0) > LINES then return name end
        if name == "menu:ghmore:up" then
            if offset == 0 then return page:row_name(ROWS + 1) end
            scroll(-1)
            return line_name(1)
        end
        if used_lines() > 0 and (name == "menu:ghmore:down" or line and line_of(before)) then
            if used_lines() == LINES then scroll(1) end
            return line_name(used_lines())
        end
        return line and page:row_name(ROWS + 1) or nil
    end,
}

function menu.show(new_view)
    view = new_view
    if not view then
        list = nil
        return page:show(nil)
    end
    if view.list ~= list then list, offset = view.list, 0 end
    page:show({name = view.name, title = view.title, message = view.message, help = "Escape: " .. view.back,
               back = view.back, rows = view.rows},
              ("%s %s %d %s %d"):format(view.key, tostring(list), list.version, tostring(list.total), offset), fill)
end

function menu.close()
    view, list = nil, nil
    page:close()
end

return menu

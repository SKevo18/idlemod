-- The leaderboard as a page of the game's own menu, and the two buttons that lead to it. The game had buttons for
-- phantoms from the internet, but their server is gone, so these get a new meaning. All places are points of a picture
-- with 800 x 600.
local ghosts = require "online.ghosts"
local texts = require("online.ghosts.texts").de
local menu = require "games.mhk_2.menu"
local game_texts = require "games.mhk_2.menu.texts"
local buttons = require "games.mhk_2.menu.buttons"
local pages = require "games.mhk_2.menu.pages"
local finish = require "mod.finish"
local mhk2 = restomod.game
local text, heading, small, small_item = mhk2.to_text, game_texts.heading, game_texts.small, game_texts.small_item

local TIMES, TIMES_CHANGED, RESULT = 0x17, 0x18, 0x0F -- pages of the game: the times of time trials, and after a race
local LOAD_BUTTON, SEND_BUTTON = 2, 1                 -- their items for phantoms, from 0
local PALE = "<color 200 200 200 255>%s</color>"
local LINES = 8                                       -- entries on each page of the leaderboard
local SETTINGS_X, LIST_X = -235, 165                  -- the middle of both columns, from the middle of the picture

local NAME_WIDTH = 180

local first = 1                                       -- the first entry that the page shows
local shown                                           -- the leaderboard that it belongs to
local shown_track, shown_class                        -- its settings

local function add_settings(page, view)
    local y = 122
    for _, row in ipairs(view.rows) do
        if row.press then
            y = y + 8
            page:add_row(row, small_item(text(row.label), 0.7), SETTINGS_X, y)
            if row.value then page:add_label(small(text(row.value), 0.5), SETTINGS_X, y + 26) end
            y = y + (row.value and 48 or 30)
        else
            page:add_label(heading(small(text(row.label), 0.5)), SETTINGS_X, y)
            page:add_row(row, small_item(row.type and page:value_of(row) or text(row.value), 0.7), SETTINGS_X, y + 18)
            y = y + 51
        end
    end
end

local function add_list(page, list)
    local total = list.total or 0
    local function turn(by)
        local pages = math.max(math.ceil(total / LINES), 1)
        first = ((first - 1) / LINES + by) % pages * LINES + 1
        page.is_old = true
    end
    local function cell(value, x, y) page:add_label(small(text(value), 0.5), x, y, menu.LEFT) end

    for line = 1, math.min(LINES, total - first + 1) do
        local entry, y = list.get(first + line - 1), 92 + line * 34
        local row = {id = "line" .. line, press = function() list.press(first + line - 1) end, change = turn}
        if entry then
            cell(entry.rank .. ".", 312, y + 5)
            page:add_picture(page.menu.driver_pictures[entry.driver - 1], 362, y, 28, 28)
            local name = text(entry.name)
            page:add_row(row, small_item(name, game_texts.fit(name, 0.6, NAME_WIDTH)), LIST_X - 70, y)
            -- Made from the address of the player, for two players with the same name.
            page:add_label(PALE:format(small(text(entry.code), 0.42)), 600, y + 7, menu.LEFT)
            cell(entry.time, 710, y + 5)
        else
            page:add_row(row, small_item("...", 0.6), LIST_X - 70, y) -- it loads now
        end
    end
    if total > LINES then
        local label = ("Seite %d/%d"):format((first - 1) / LINES + 1, math.ceil(total / LINES))
        page:add_row({id = "page", change = turn}, small_item(label, 0.7), LIST_X, 415)
    end
end

local page = pages.add {
    number = 0x41,
    build = function(page, view)
        add_settings(page, view)
        add_list(page, view.list)
        if view.message then page:add_label(heading(small(text(view.message), 0.6)), LIST_X, 465) end
    end,
    back = ghosts.back,
    leave = function(current)
        current.score_track, current.score_class = shown_track - 1, shown_class - 1
        menu.set_page(current, TIMES)
    end,
}

for _, number in ipairs{TIMES, TIMES_CHANGED} do
    buttons.take_button(number, LOAD_BUTTON, function()
        return small_item("Online-Bestzeiten", 0.8)
    end, function(current)
        ghosts.open(current.score_track + 1, current.score_class + 1)
    end)
end

-- After a time trial. It says what happened to the run, and it is a button while the player can submit it.
buttons.take_button(RESULT, SEND_BUTTON, function()
    if mhk2.parameters().mode ~= mhk2.modes.time_trial then return end
    if finish.has_cheated() then return heading(small(text(texts.cheat), 0.8)), true end
    if ghosts.has_run() then return small_item(text(ghosts.message() or texts.submit), 0.8) end
    return heading(small(text(ghosts.message() or texts.broken), 0.8)), true
end, ghosts.submit)

local function show(view)
    if view then
        if view.list ~= shown then shown, first = view.list, 1 end
        for _, row in ipairs(view.rows) do
            shown_track, shown_class = row.track or shown_track, row.class or shown_class
        end
        view.key = ("%s\n%d"):format(view.key, view.list.version)
    end
    page:show(view)
end

return {show = show, close = function() page:close() end}

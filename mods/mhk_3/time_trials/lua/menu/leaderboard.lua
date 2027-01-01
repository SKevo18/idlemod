-- The leaderboard with the widgets of the game. It lies over the page for time trials, which has the button, and it
-- uses the picture behind the high scores of the game.

local ghosts = require "online.ghosts"
local gui = require "games.mhk_3.ui.gui"
local pages = require "games.mhk_3.ui.pages"

local GREY = "FF505050"
local ROWS, ROW_HEIGHT = 10, 36
local LEFT, WIDTH = 44, 300         -- of the choices
local LIST, TOP = 366, 176          -- of the leaderboard

local owner

-- What one line of the leaderboard shows of an entry
local COLUMNS = {
    {x = 0, width = 56, align = "RightAligned", get = function(entry) return entry.rank .. "." end},
    {x = 66, width = 318, get = function(entry) return entry.is_ghost and "> " .. entry.name or entry.name end},
    {x = 388, width = 90, font = "Small", color = GREY, get = function(entry) return entry.code end},
    {x = 478, width = 116, align = "RightAligned", get = function(entry) return entry.time end},
}

local function add_list(page)
    local list, first = nil, 0 -- entries above the first line

    local function total() return list and list.total or 0 end
    local function turn(by)
        local wanted = first + by * ROWS
        if wanted >= 0 and wanted < total() then first = wanted end
    end

    -- This has to be the first update, because the others show the result.
    owner.on_update(function()
        if list ~= owner.view.list then list, first = owner.view.list, 0 end
    end)
    list = owner.view.list
    for i = 1, ROWS do
        local y = TOP + (i - 1) * ROW_HEIGHT
        for _, column in ipairs(COLUMNS) do
            owner.live(page, LIST + column.x, y, column.width, ROW_HEIGHT, function()
                local entry = list.get(first + i)
                return entry and column.get(entry)
            end, {font = column.font, color = column.color, align = column.align})
        end
        -- Clicks go to the window on top, so this lies over the texts.
        gui.picture_button(page, LIST, y, 600, ROW_HEIGHT, "ChipRacer image:TransparentBrush",
                           "ChipRacer image:TransparentBrush", function() list.press(first + i) end)
    end
    owner.live(page, LIST + 364, TOP + ROWS * ROW_HEIGHT + 2, 230, 28, function()
        if total() == 0 then return end
        return ("%d - %d / %d"):format(first + 1, math.min(first + ROWS, total()), total())
    end, {font = "Small", align = "RightAligned"})
    gui.arrow(page, 196, 610, "Left", function() turn(-1) end)
    gui.arrow(page, 774, 610, "Right", function() turn(1) end)
end

-- The value of a row with its label and a separator in front
local function with_label(id, separator)
    return function()
        local row = owner.row(id)
        return row.label .. separator .. row.value
    end
end

local layouts = {}

function layouts.ghosts(page)
    owner.live(page, 330, 32, 386, 40, function() return owner.view.title end, {font = "Large", align = "HorzCentred"})
    gui.arrow(page, 243, 54, "Left", owner.change("track", -1))
    gui.arrow(page, 747, 54, "Right", owner.change("track", 1))
    owner.live(page, 330, 78, 386, 40, owner.value("track"), {align = "HorzCentred"})
    gui.arrow(page, 359, 645, "Left", owner.change("class", -1))
    gui.arrow(page, 613, 645, "Right", owner.change("class", 1))
    owner.live(page, 440, 650, 150, 44, owner.value("class"), {align = "HorzCentred"})

    gui.label(page, LEFT, 172, WIDTH, 28, owner.row("name").label)
    owner.add_input(page, "name", LEFT, 200, WIDTH, 16)
    owner.add_choice(page, "driver", LEFT, 250, WIDTH)
    owner.add_choice(page, "laps", LEFT, 300, WIDTH, nil, with_label("laps", ": "))
    owner.add_choice(page, "show", LEFT, 350, WIDTH, {font = "Small"})
    owner.add_choice(page, "upload", LEFT, 400, WIDTH, {font = "Small"}, with_label("upload", ":\n"))
    if owner.row("submit") then -- its place stays empty without it, so nothing else moves
        gui.button(page, LEFT, 450, WIDTH, 36, owner.row("submit").label, owner.press("submit"))
        owner.live(page, LEFT, 485, WIDTH, 22, owner.value("submit"), {font = "Small", align = "HorzCentred"})
    end
    gui.button(page, LEFT, 508, WIDTH, 40, owner.row("alone").label, owner.press("alone"), "Small")

    add_list(page)
    owner.live(page, 180, 718, 680, 32, function() return owner.view.message end, {align = "HorzCentred"})
    owner.add_back(page)
end

local function open()
    local settings = owner.menu().settings
    ghosts.open(settings.trial_track + 1, settings.trial_class + 1, settings.trial_laps)
end

owner = pages.new {
    game_page = function(menu) return menu.time_trial end, opens_game_page = true,
    layouts = layouts, back = ghosts.back,
    add_button = function(window) gui.button(window, 640, 548, 240, 44, "Geister", open) end,
    background = "Highscores image:Background",
    key = function() return owner.row("submit") and "submit" or "" end,
}

return owner.show

-- The page of a room, with its players, the last results and the settings.
local menu = require "games.mhk_2.menu"
local texts = require "games.mhk_2.menu.texts"
local mhk2 = restomod.game
local text, heading = mhk2.to_text, texts.heading

-- The players on the left and the last results on the right.
local function add_tables(page, view)
    local function cell(value, x, y, is_own, width)
        value = text(value)
        value = texts.small(value, width and texts.fit(value, 0.5, width) or 0.5)
        page:add_label(is_own and value or heading(value), x, y, menu.LEFT)
    end
    page:add_line(150, 700)
    for i, player in ipairs(view.players) do
        local y = 140 + i * 25
        cell(player.name, 60, y, player.is_own, 172)
        cell(mhk2.drivers[player.driver] or "", 240, y, player.is_own)
        cell(player.detail, 370, y, player.is_own)
    end
    for i, result in ipairs(view.results) do
        local y = 140 + i * 25
        cell(("%d."):format(i), 490, y)
        cell(result.name, 520, y, false, 158)
        cell(result.time, 685, y)
    end
    page:add_line(345, 700)
end

local function build(page, view)
    add_tables(page, view)
    local y = 360
    if view.message then
        page:add_label(heading(texts.small(text(view.message), 0.6)), 0, y)
        y = y + 28
    end
    for _, row in ipairs(view.rows) do
        local value = text(row.value and row.label .. ": " .. row.value or row.label)
        if row.press or row.change then
            page:add_row(row, texts.small_item(value, 0.8), 0, y)
        else
            page:add_label(heading(texts.small(value, 0.8)), 0, y)
        end
        y = y + 33
    end
end

return build

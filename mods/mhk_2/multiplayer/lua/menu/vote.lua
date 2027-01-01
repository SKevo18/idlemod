-- The page for the vote about the next track, with a picture of each track.
local menu = require "games.mhk_2.menu"
local texts = require "games.mhk_2.menu.texts"
local mhk2 = restomod.game
local text, is_pressed = mhk2.to_text, menu.is_pressed

local VOTE_COLUMNS = 4

local vote = {}

function vote.build(page, view)
    for i, row in ipairs(view.rows) do
        local column, line = (i - 1) % VOTE_COLUMNS, math.floor((i - 1) / VOTE_COLUMNS)
        local x, y = 120 + column * 187, 130 + line * 175
        page:add_picture(page.menu.track_pictures[row.track - 1], x - 80, y, 160, 121)
        local value = texts.small_item(text(row.value and row.label .. ": " .. row.value or row.label), 0.6)
        if row.is_marked then value = "<font 30px_orange>" .. value .. "</font>" end
        page:add_row(row, value, x - 400, y + 124)
        page:add_area(row, x - 80, y, 160, 145)
    end
    local names = {}
    for i, player in ipairs(view.players) do names[i] = text(player.name) end
    names = table.concat(names, ", ")
    page:add_label(texts.heading(texts.small(names, texts.fit(names, 0.5, 760))), 0, 490)
end

local function rows_by_place(page)
    local list = {}
    for item in pairs(page.rows) do list[#list + 1] = item end
    table.sort(list)
    return list
end

-- The tracks of a vote lie in a grid, and the back button is below it.
function vote.move(page, current, before)
    if page.view.name ~= "vote" then return end
    local list, place = rows_by_place(page), nil
    for i, item in ipairs(list) do
        if item == before then place = i end
    end
    if not place then return end
    local tracks = #list - 1
    local step = is_pressed("menu left") and -1 or is_pressed("menu right") and 1 or 0
    if step ~= 0 then mhk2.play("MENU_preselect") end
    if is_pressed("menu up") then step = -VOTE_COLUMNS end
    if is_pressed("menu down") then step = VOTE_COLUMNS end
    if step == 0 then return end
    local to = place + step
    if place > tracks then to = step < 0 and tracks - VOTE_COLUMNS + 1 or 1
    elseif to > tracks then to = #list
    elseif to < 1 then to = step == -1 and #list or place end
    current.selected = list[to]
end

return vote

-- The screens of online races as pages of the game's own menu: the button in the main menu, and one page for each view
-- of runtime/lua/multiplayer/screens.lua. All places are points of a picture with 800 x 600.
local mp = require "online.multiplayer"
local adapter = ...
local mhk2 = idlemod.game
local menu = require "games.mhk_2.menu"
local text, heading, is_pressed = mhk2.to_text, menu.heading, menu.is_pressed

local VOTE_COLUMNS = 4

local function add_driver_picture(page, driver, x, y, size)
    if driver >= 1 and driver <= 7 then page:add_picture(page.menu.driver_pictures[driver - 1], x, y, size, size) end
end

local pages = {}

function pages.home(page, view)
    local name, driver, code = page:find_row("name"), page:find_row("driver"), page:find_row("code")
    page:add_label(heading(text(name.label)), -190, 135)
    page:add_row(name, menu.small_item(page:value_of(name), 0.8), -190, 170)
    page:add_label(heading(text(driver.label)), -190, 225)
    add_driver_picture(page, driver.driver, 135, 262, 150)
    page:add_row(driver, text(driver.value), -190, 415)
    page:add_row(page:find_row("quick"), text(page:find_row("quick").label), 190, 170)
    page:add_row(page:find_row("create"), text(page:find_row("create").label), 190, 215)
    page:add_label(heading(text(code.label)), 190, 290)
    page:add_row(code, page:value_of(code), 190, 325)
    page:add_row(page:find_row("join"), text(page:find_row("join").label), 190, 370)
    if view.message then page:add_label(heading(menu.small(text(view.message), 0.7)), 0, 465) end
end

-- The players on the left and the last results on the right.
local function add_tables(page, view)
    local function cell(value, x, y, is_own, width)
        value = text(value)
        value = menu.small(value, width and menu.fit(value, 0.5, width) or 0.5)
        page:add_label(is_own and value or heading(value), x, y, menu.LEFT)
    end
    page:add_line(150, 700)
    for i, player in ipairs(view.players) do
        local y = 140 + i * 25
        cell(player.name, 60, y, player.is_own, 172)
        cell(adapter.drivers[player.driver] or "", 240, y, player.is_own)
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

function pages.room(page, view)
    add_tables(page, view)
    local y = 360
    if view.message then
        page:add_label(heading(menu.small(text(view.message), 0.6)), 0, y)
        y = y + 28
    end
    for _, row in ipairs(view.rows) do
        local value = text(row.value and row.label .. ": " .. row.value or row.label)
        if row.press or row.change then
            page:add_row(row, menu.small_item(value, 0.8), 0, y)
        else
            page:add_label(heading(menu.small(value, 0.8)), 0, y)
        end
        y = y + 33
    end
end

function pages.vote(page, view)
    for i, row in ipairs(view.rows) do
        local column, line = (i - 1) % VOTE_COLUMNS, math.floor((i - 1) / VOTE_COLUMNS)
        local x, y = 120 + column * 187, 130 + line * 175
        page:add_picture(page.menu.track_pictures[row.track - 1], x - 80, y, 160, 121)
        local value = menu.small_item(text(row.value and row.label .. ": " .. row.value or row.label), 0.6)
        if row.is_marked then value = "<font 30px_orange>" .. value .. "</font>" end
        page:add_row(row, value, x - 400, y + 124)
        page:add_area(row, x - 80, y, 160, 145)
    end
    local names = {}
    for i, player in ipairs(view.players) do names[i] = text(player.name) end
    names = table.concat(names, ", ")
    page:add_label(heading(menu.small(names, menu.fit(names, 0.5, 760))), 0, 490)
end

local function rows_by_place(page)
    local list = {}
    for item in pairs(page.rows) do list[#list + 1] = item end
    table.sort(list)
    return list
end

-- The tracks of a vote lie in a grid, and the back button is below it.
local function move_in_grid(page, current, before)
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

menu.add_main_button("Multiplayer", mp.open)

return menu.page {
    number = 0x40,
    code_row = "code",
    build = function(page, view) pages[view.name](page, view) end,
    move = move_in_grid,
    back = mp.back,
    leave = function(current) menu.set_page(current, 0) end,
}

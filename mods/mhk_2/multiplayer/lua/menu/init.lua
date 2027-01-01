-- The screens of online races as pages of the game's own menu. There is the button in the main menu, and one page for
-- each view of runtime/lua/online/multiplayer/screens.lua. All places are points of a picture with 800 x 600.
local mp = require "online.multiplayer"
local game_menu = require "games.mhk_2.menu"
local texts = require "games.mhk_2.menu.texts"
local buttons = require "games.mhk_2.menu.buttons"
local pages = require "games.mhk_2.menu.pages"
local vote = require "mod.menu.vote"
local text, heading = restomod.game.to_text, texts.heading

local function add_driver_picture(page, driver, x, y, size)
    if driver >= 1 and driver <= 7 then page:add_picture(page.menu.driver_pictures[driver - 1], x, y, size, size) end
end

local build = {room = require "mod.menu.room", vote = vote.build}

function build.home(page, view)
    local name, driver, code = page:find_row("name"), page:find_row("driver"), page:find_row("code")
    page:add_label(heading(text(name.label)), -190, 135)
    page:add_row(name, texts.small_item(page:value_of(name), 0.8), -190, 170)
    page:add_label(heading(text(driver.label)), -190, 225)
    add_driver_picture(page, driver.driver, 135, 262, 150)
    page:add_row(driver, text(driver.value), -190, 415)
    page:add_row(page:find_row("quick"), text(page:find_row("quick").label), 190, 170)
    page:add_row(page:find_row("create"), text(page:find_row("create").label), 190, 215)
    page:add_label(heading(text(code.label)), 190, 290)
    page:add_row(code, page:value_of(code), 190, 325)
    page:add_row(page:find_row("join"), text(page:find_row("join").label), 190, 370)
    if view.message then page:add_label(heading(texts.small(text(view.message), 0.7)), 0, 465) end
end

buttons.add_main_button("Multiplayer", mp.open)

local page = pages.add {
    number = 0x40,
    code_row = "code",
    build = function(page, view) build[view.name](page, view) end,
    move = vote.move,
    back = mp.back,
    leave = function(current) game_menu.set_page(current, 0) end,
}

return {
    show = function(view) page:show(view) end,
    close = function() page:close() end,
}

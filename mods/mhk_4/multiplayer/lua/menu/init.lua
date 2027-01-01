-- The pages of online races in the menu of the game, and the button that opens them.

local mp = require "online.multiplayer"
local builder = require "games.mhk_4.ui.builder"
local pages = require "games.mhk_4.ui.pages"
local mhk4 = restomod.game
local gui, symbols = mhk4.gui, mhk4.symbols

local show_main_page = restomod.func(symbols.show_main_page)

local owner = pages.new {
    prefix = "Online_", back = mp.back,
    makers = {home = require "mod.menu.home", room = require "mod.menu.room", vote = require "mod.menu.vote"},
    leave = function(menu) pages.fade_out(menu, menu.main_page) end,
    return_to = function(menu) show_main_page(menu) end,
}

-- The button of the LAN mode is in the middle of the page, so the ones below it make room.
restomod.hook(symbols.create_main_page, function(original, menu)
    original(menu)
    local button = builder.new("MainMenu/Online").button(menu.main_page, {0, 0.597, 0.3, 0.672}, mp.open)
    gui.set(button, "HorizontalAlignment", "Centre")
    gui.set_text(button, "Multiplayer")
    for i, other in ipairs {menu.highscores_button, menu.options_button, menu.credits_button} do
        gui.set(other, "UnifiedAreaRect", builder.rect {0, 0.597 + i * 0.0889, 0.3, 0.672 + i * 0.0889})
    end
end)

return {show = owner.show}

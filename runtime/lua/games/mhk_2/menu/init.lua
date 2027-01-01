-- The menu of Moorhuhn Kart 2, for mods that add to it. Mods share the files of this folder, so there is one owner of
-- the hooks. All places are points of a picture with 800 x 600.
--   texts.lua      texts with the tags of the game
--   buttons.lua    buttons in the pages of the game
--   pages.lua      pages of a mod
--   input.lua      what the player does on such a page
local ffi = require "ffi"
local mhk2 = restomod.game

local menu = {
    LEFT = 0, MIDDLE = 2, -- where a text is
    LABEL = 0, BUTTON = 1, LINE = 2, CHOICE = 3, -- kinds of items
}

menu.set_page = restomod.func(mhk2.symbols.set_page)
function menu.current() return ffi.cast("mhk2_menu *", mhk2.menu()) end
function menu.is_pressed(action) return mhk2.read_input(action) ~= 0 end

return menu

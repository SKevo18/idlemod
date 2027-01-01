-- The leaderboard with the windows of the game. Its button is on the page with the best times of single races, which
-- has the same tracks, classes and laps, and on the page "Einzelrennen", which needs a profile.

local ghosts = require "online.ghosts"
local builder = require "games.mhk_4.ui.builder"
local pages = require "games.mhk_4.ui.pages"
local mhk4 = restomod.game
local symbols = mhk4.symbols

local show_single_page = restomod.func(symbols.show_single_page)
local hide_single_page = restomod.func(symbols.hide_single_page)
local show_highscores_page = restomod.func(symbols.show_highscores_page)
local next_track = restomod.func(symbols.next_track)
local next_class = restomod.func(symbols.next_class)
local next_laps = restomod.func(symbols.next_laps)

-- The page of the game from which the player came, and what it showed, as {is_single, track, class, laps}
local origin

local function open_from_highscores()
    local menu = mhk4.program().menu
    local laps = menu.highscores_laps
    origin = {
        track = menu.highscores_track, class = menu.highscores_class, laps = (laps == 5 or laps == 8) and laps or 3,
    }
    ghosts.open(origin.track + 1, origin.class + 1, origin.laps)
end

local function open_from_single()
    local menu = mhk4.program().menu
    origin = {is_single = true, track = menu.single_track, class = menu.single_class, laps = menu.single_laps}
    ghosts.open(origin.track + 1, origin.class + 1, origin.laps)
end

local function leave(menu)
    if origin.is_single then hide_single_page(menu) else pages.fade_out(menu, menu.highscores_page) end
end

local function return_to(menu)
    if not origin.is_single then
        menu.highscores_track, menu.highscores_class, menu.highscores_laps = origin.track, origin.class, origin.laps
        return show_highscores_page(menu, 1)
    end
    show_single_page(menu)
    -- The page starts with the first ones again, and its arrows also change the pictures and texts.
    for field, go_on in pairs {track = next_track, class = next_class, laps = next_laps} do
        for _ = 1, #builder.TRACK_IMAGES do
            if menu["single_" .. field] == origin[field] then break end
            go_on(menu, nil)
        end
    end
end

local owner = pages.new {
    prefix = "Ghosts_", makers = {ghosts = require "mod.menu.page"}, back = ghosts.back,
    leave = leave, return_to = return_to,
}

local function add_button(name, page, area, handler)
    mhk4.gui.set_text(builder.new(name).button(page, area, handler), "Geister")
end

restomod.hook(symbols.create_highscores_page, function(original, menu)
    original(menu)
    add_button("HighscoresSingle/Ghosts", menu.highscores_page, {0.805, 0.665, 0.982, 0.74}, open_from_highscores)
end)

restomod.hook(symbols.create_single_page, function(original, menu)
    original(menu)
    add_button("SingleRace/Ghosts", menu.single_page, {0.37, 0.9, 0.63, 0.975}, open_from_single)
end)

return {show = owner.show}

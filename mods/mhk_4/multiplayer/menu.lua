-- Shows the screens and the HUD of online races with the windows of the game.

local mp = require "online.multiplayer"
local pages = require "games.mhk_4.pages"
local hud_parts = require "games.mhk_4.hud"
local mhk4 = idlemod.game
local gui, symbols = mhk4.gui, mhk4.symbols

local TRACK_IMAGES, DRIVER_IMAGES, NOTHING = pages.TRACK_IMAGES, pages.DRIVER_IMAGES, pages.NOTHING
local YELLOW, WHITE, colours = pages.YELLOW, pages.WHITE, pages.colours
local MAX_PLAYERS, MAX_MESSAGES = 7, 4

local show_main_page = idlemod.func(symbols.show_main_page)

-- A frame with the pictures and the names of the players
local function add_players(page, build, area, last, portrait_width)
    local owner = page.owner
    local frame = build.image(page.root, area, true, true)
    local lines = {}
    for i = 1, MAX_PLAYERS do
        local y = 0.03 + (i - 1) * (last - 0.03) / MAX_PLAYERS
        local bottom = y + 0.92 * (last - 0.03) / MAX_PLAYERS
        lines[i] = {
            image = build.image(frame, {0.04, y, 0.04 + portrait_width, bottom}),
            name = build.label(frame, {0.07 + portrait_width, y, 0.68, bottom}, 18),
            detail = build.label(frame, {0.6, y, 0.96, bottom}, 18, "RightAligned"),
        }
    end
    local subtitle = build.label(frame, {0.04, last, 0.96, 0.98}, 26, "RightAligned", YELLOW)
    return function()
        for i, line in ipairs(lines) do
            local player = owner.view.players[i]
            local image = player and DRIVER_IMAGES[player.driver]
            gui.set(line.image, "Image", image and "set:PortraitsSmall image:" .. image or NOTHING)
            gui.set_text(line.name, player and player.name or "")
            gui.set(line.name, "TextColours", colours(player and player.is_own and YELLOW or WHITE))
            gui.set_text(line.detail, player and player.detail or "")
        end
        gui.set_text(subtitle, owner.view.subtitle or "")
    end
end

local makers = {}

function makers.home(page, build)
    local root, owner = page.root, page.owner
    local update_frame, update_driver = pages.add_frame(page, build), pages.add_driver(page, build, 0.2)
    local update_name, name_frame = pages.add_input(page, build, "name", {0.55, 0.13, 0.95}, 16)
    local buttons = {
        quick = build.button(root, {0.55, 0.31, 0.95, 0.385}, owner.press("quick")),
        create = build.button(root, {0.55, 0.4, 0.95, 0.475}, owner.press("create")),
    }
    local update_code, code_frame = pages.add_input(page, build, "code", {0.55, 0.55, 0.95}, 5)
    buttons.join = build.button(root, {0.55, 0.705, 0.95, 0.78}, owner.press("join"))

    function page.update()
        update_frame()
        update_driver()
        update_name()
        update_code()
        for id, button in pairs(buttons) do gui.set_text(button, owner.row(id).label) end
    end

    function page.frame()
        name_frame()
        code_frame()
    end
end

function makers.room(page, build)
    local root, owner = page.root, page.owner
    local update_frame, update_driver = pages.add_frame(page, build), pages.add_driver(page, build, 0.105)
    local settings = {}
    for i, id in ipairs {"pick", "laps", "class"} do
        local y = 0.11 + (i - 1) * 0.115
        settings[id] = {
            label = build.label(root, {0.56, y, 0.97, y + 0.04}, 18, "HorzCentred"),
            value = build.label(root, {0.63, y + 0.04, 0.9, y + 0.105}, 26, "HorzCentred"),
            less = build.arrow(root, {0.575, y + 0.04, 0.624, y + 0.105}, "Left", owner.change(id, -1)),
            more = build.arrow(root, {0.906, y + 0.04, 0.955, y + 0.105}, "Right", owner.change(id, 1)),
        }
    end
    local update_players = add_players(page, build, {0.03, 0.525, 0.56, 0.88}, 0.85, 0.066)
    local results_frame = build.image(root, {0.58, 0.525, 0.97, 0.88}, true, true)
    local results = {}
    for i = 1, MAX_PLAYERS do
        local y = 0.03 + (i - 1) * 0.134
        results[i] = {
            name = build.label(results_frame, {0.05, y, 0.7, y + 0.125}, 18),
            time = build.label(results_frame, {0.6, y, 0.95, y + 0.125}, 18, "RightAligned"),
        }
    end
    local start_button = build.round_button(root, "{{0.92,0},{0.895,0},{1,-10},{1,-10}}", "Start", owner.press("start"))
    local start_label = build.label(root, "{{0.65,0},{0.895,0},{0.92,-10},{1,-10}}", 26, "RightAligned")

    function page.update()
        update_frame()
        update_driver()
        update_players()
        for id, setting in pairs(settings) do
            local row = owner.row(id)
            gui.set_text(setting.label, row and row.label or "")
            gui.set_text(setting.value, row and row.value or "")
            local can_change = row ~= nil and row.change ~= nil
            gui.show(setting.less, can_change)
            gui.show(setting.more, can_change)
        end
        gui.show(results_frame, #owner.view.results > 0)
        for i, line in ipairs(results) do
            local result = owner.view.results[i]
            gui.set_text(line.name, result and ("%d. %s"):format(i, result.name) or "")
            gui.set_text(line.time, result and result.time or "")
        end
        local start = owner.row("start")
        gui.show(start_button, start ~= nil)
        gui.set_text(start_label, start and start.label or "")
    end
end

function makers.vote(page, build)
    local root, owner = page.root, page.owner
    local update_frame = pages.add_frame(page, build)
    local tracks = {}
    for i, image in ipairs(TRACK_IMAGES) do
        local x, y = 0.03 + (i - 1) % 3 * 0.2, 0.11 + math.floor((i - 1) / 3) * 0.255
        build.image(root, {x, y, x + 0.18, y + 0.2}, true, true)
        build.picture_button(root, {x + 0.008, y + 0.0107, x + 0.172, y + 0.1893}, "set:Tracks image:" .. image,
                             owner.press("track" .. i))
        tracks[i] = {
            mark = build.image(root, {x + 0.135, y + 0.14, x + 0.18, y + 0.2}),
            label = build.label(root, {x - 0.01, y + 0.202, x + 0.19, y + 0.245}, 18, "HorzCentred"),
        }
    end
    local update_players = add_players(page, build, {0.64, 0.11, 0.97, 0.565}, 0.85, 0.105)

    function page.update()
        update_frame()
        update_players()
        for i, track in ipairs(tracks) do
            local row = owner.row("track" .. i)
            gui.set_text(track.label, not row and "" or row.value and ("%s: %s"):format(row.label, row.value) or row.label)
            gui.set(track.label, "TextColours", colours(row and row.is_marked and YELLOW or WHITE))
            gui.set(track.mark, "Image", row and row.is_marked and "set:Speed image:IconHook" or NOTHING)
        end
    end
end

local owner = pages.new {
    prefix = "Online_", makers = makers, back = mp.back,
    leave = function(menu) pages.fade_out(menu, menu.main_page) end,
    return_to = function(menu) show_main_page(menu) end,
}

-- The button of the LAN mode is in the middle of the page, so the ones below it make room.
idlemod.hook(symbols.create_main_page, function(original, menu)
    original(menu)
    local button = pages.builder("MainMenu/Online").button(menu.main_page, {0, 0.597, 0.3, 0.672}, mp.open)
    gui.set(button, "HorizontalAlignment", "Centre")
    gui.set_text(button, "Multiplayer")
    for i, other in ipairs {menu.highscores_button, menu.options_button, menu.credits_button} do
        gui.set(other, "UnifiedAreaRect", pages.rect {0, 0.597 + i * 0.0889, 0.3, 0.672 + i * 0.0889})
    end
end)

local hud

local function create_hud()
    local root, build = hud_parts.create("Online_hud")
    hud = {root = root, show_nametags = hud_parts.nametags(root, build, MAX_PLAYERS - 1), messages = {}, standings = {}}
    for i = 1, MAX_MESSAGES do
        hud.messages[i] = {window = build.label(root, {0.1, 0.17 + i * 0.05, 0.9, 0.22 + i * 0.05}, 26, "HorzCentred", YELLOW),
                           text = ""}
    end
    hud.frame = build.image(root, {0.01, 0.26, 0.36, 0.64}, true, true)
    gui.show(hud.frame, false)
    for i = 1, MAX_PLAYERS do
        local y = 0.03 + (i - 1) * 0.134
        hud.standings[i] = {
            name = {window = build.label(hud.frame, {0.05, y, 0.7, y + 0.125}, 18), text = ""},
            detail = {window = build.label(hud.frame, {0.6, y, 0.95, y + 0.125}, 18, "RightAligned"), text = ""},
        }
    end
end

local menu = {show = owner.show}

-- Runs while the game draws a race, between the scene and the HUD. The start window of the game already says that the
-- others are not there yet.
function menu.draw_hud(is_waiting)
    local content = mp.hud()
    if not content then return end
    if not hud then create_hud() end
    if is_waiting then table.remove(content.messages, 1) end

    hud.show_nametags(content.nametags)
    for i, label in ipairs(hud.messages) do hud_parts.set(label, content.messages[i] or "") end

    local standings = content.standings
    if (standings ~= nil) ~= hud.shows_standings then
        hud.shows_standings = standings ~= nil
        gui.show(hud.frame, hud.shows_standings)
    end
    for i, line in ipairs(standings and hud.standings or {}) do
        local entry = standings[i]
        local colour = entry and entry.is_own and YELLOW or WHITE
        hud_parts.set(line.name, entry and ("%d. %s"):format(entry.place, entry.name) or "", colour)
        hud_parts.set(line.detail, entry and entry.detail or "", colour)
    end
end

function menu.delete_hud()
    if hud then gui.destroy(hud.root) end
    hud = nil
end

return menu

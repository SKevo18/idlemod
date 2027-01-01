-- Shows the views of the multiplayer module with the menus and the HUD of the game. mod.gopatch adds the elements to
-- Menu.ini and Overlay.ini, and this fills them.
local mp = require "online.multiplayer"
local kart_menu = require "engines.kart.menu"
local call = idlemod.game.functions
local set_text, element, show = kart_menu.set_text, kart_menu.element, kart_menu.show
local BLACK, RED = kart_menu.BLACK, kart_menu.RED

-- Numbers of elements in mod.gopatch
local ROWS, LINES, TAGS, MESSAGES, STANDINGS = 6, 10, 7, 4, 8
local RESULTS_TIME = 6          -- seconds
local TRACKS = 10
local DRIVERS = {"moorhuhn", "lesshuhn", "moorfrosch", "pumpkin", "schneemann"}

-- In a vote, the button below the picture of a track takes the place of the rows.
local PICTURE = "menu:middle-box:multiplayer"

local menu = {SCREEN = "go:screen:multiplayer"}
local view                      -- what the screen shows now, or nil
local shown_track = 1           -- the picture in a vote
local results_end = 0           -- until then a vote shows the results of the last race in place of the tracks

local function is_vote() return view ~= nil and view.name == "vote" end

-- The menu

-- The players, or the tracks with their votes.
local function show_list(overlay, lines)
    for i = 1, LINES do
        local line = lines[i] or {"", ""}
        set_text(overlay, "mpname" .. i, line[1])
        set_text(overlay, "mpdetail" .. i, line[2])
        for _, part in ipairs {"name", "detail"} do
            kart_menu.set_color(overlay, ("menu:mplist:%s%d"):format(part, i), line.color or BLACK)
        end
    end
end

local function player_lines()
    local lines, has_line = {}, {}
    for place, result in ipairs(view.results or {}) do
        lines[#lines + 1] = {("%d. %s"):format(place, result.name), result.time}
        has_line[result.name] = lines[#lines]
    end
    for _, player in ipairs(view.players or {}) do
        local line = has_line[player.name]
        if line then has_line[player.name] = nil else
            line = {player.name, player.detail}
            lines[#lines + 1] = line
        end
        if player.is_own then line.color = RED end
    end
    return lines
end

local function track_lines()
    local lines = {}
    for track, row in ipairs(view.rows) do
        lines[track] = {(track == shown_track and "> " or "") .. row.label, row.value or "", color = row.is_marked and RED}
    end
    return lines
end

local function driver_name()
    for _, row in ipairs(view.rows) do if row.driver then return row.value end end
end

local function fill(overlay, shows_tracks)
    local is_home = view.name == "home"
    show(overlay, "menu:main:multiplayer", not is_home)
    show_list(overlay, shows_tracks and track_lines() or player_lines())
    for i, name in ipairs(DRIVERS) do
        show(overlay, "menu:characterbox:multiplayer:" .. name, is_home and mp.driver() == i)
        show(overlay, "menu:mpface:" .. name, view.name == "room" and #view.rows < ROWS - 1 and mp.driver() == i)
    end
    set_text(overlay, "mpdriver", is_home and driver_name() or "")
    for i = 1, TRACKS do show(overlay, "menu:trackbox:multiplayer:track:" .. i, is_vote() and shown_track == i) end
    local row = view.rows[shown_track]
    set_text(overlay, "mptrack", is_vote() and row and row.label or "")
    for _, name in ipairs {"menu:button:prev:multiplayer", "menu:button:next:multiplayer", PICTURE,
                           "menu:middle-text:multiplayer"} do
        show(overlay, name, is_vote())
    end
end

-- What the buttons do. The number is the one of a row, or 0 for the button below the picture and its arrows.
local actions = {}
function actions.open() mp.open() end
function actions.press(number)
    results_end = 0
    local row = view and view.rows[number == 0 and shown_track or number]
    if row and row.press then row.press() end
end
local function change(number, by)
    results_end = 0
    if not view then return end
    if number == 0 then
        shown_track = (shown_track - 1 + by) % #view.rows + 1
    elseif view.rows[number] and view.rows[number].change then
        view.rows[number].change(by)
    end
end
function actions.less(number) change(number, -1) end
function actions.more(number) change(number, 1) end

local page = kart_menu.page {
    screen = "multiplayer", prefix = "mp", parent = "mainmenu",
    back = mp.back,
    command = function(action, number) if actions[action] then actions[action](number) end end,
    choose = function(name)
        if is_vote() and (name == PICTURE or name:find("^menu:button:%a+:multiplayer$")) then return name end
    end,
    first = function() return is_vote() and PICTURE or nil end,
}

function menu.show(new_view)
    if new_view and new_view.name == "leave" then return end
    local is_new = not view or not new_view or view.name ~= new_view.name
    view = new_view
    if not view then return page.show(nil) end
    if is_vote() then
        shown_track = math.min(shown_track, #view.rows)
        if is_new then results_end = #view.results > 0 and idlemod.time() + RESULTS_TIME or 0 end
    end
    local shows_tracks = is_vote() and idlemod.time() >= results_end
    page.show({name = view.name, title = view.title, message = view.message, back = view.back,
               help = view.subtitle or "Escape: " .. view.back, rows = is_vote() and {} or view.rows},
              ("%s %d %s"):format(view.key, shown_track, shows_tracks),
              function(overlay) fill(overlay, shows_tracks) end)
end

-- A race begins, and the track takes the place of the menu.
function menu.close()
    view = nil
    page.close()
end

-- The HUD of a race

-- Runs before the game draws the HUD.
function menu.draw_hud(track)
    local overlay, hud = track.overlay, mp.hud()
    if overlay == nil then return end
    for i = 1, TAGS do
        kart_menu.place_tag(overlay, "overlay:text:mp:tag" .. i, "mptag" .. i, hud and hud.nametags[i])
    end
    for i = 1, MESSAGES do set_text(overlay, "mpmessage" .. i, hud and hud.messages[i] or "") end
    local standings = hud and hud.standings
    show(overlay, "overlay:mpstandings", standings)
    for i = 1, STANDINGS do
        local line = standings and standings[i]
        set_text(overlay, "mpplace" .. i, line and ("%d. %s"):format(line.place, line.name) or "")
        set_text(overlay, "mptime" .. i, line and line.detail or "")
        for _, part in ipairs {"place", "time"} do
            kart_menu.set_color(overlay, ("overlay:text:mp:%s%d"):format(part, i), line and line.is_own and RED or BLACK)
        end
    end
end

-- Changes the HUD and the menu of the track for a race with others. Its number of laps is always 3 in Text.ini, and the
-- game asks "Rennen neu starten?" for its button "Rennen beenden".
function menu.prepare_track(track, laps)
    local lap = element(track.overlay, "overlay:text:big:lap")
    local question = element(track.restart_question, "menu:securetext:restart")
    if lap then call.set_string(lap.text, "RUNDE [Lap Number]/" .. laps, 19 + #tostring(laps)) end
    if question then call.set_string(question.text, "RENNEN VERLASSEN?", 17) end
end

return menu

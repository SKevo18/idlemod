-- The screens of online races and the texts over a race, made of the widgets of the game (runtime/lua/games/mhk_3/gui.lua).
-- The pages lie over the main menu, which has the button.

local mp = require "online.multiplayer"
local gui = require "games.mhk_3.gui"
local pages = require "games.mhk_3.pages"
local hud = require "games.mhk_3.hud"

local RED = gui.RED

local owner
local layouts = {}

local function add_frame(page)
    owner.live(page, 180, 112, 680, 40, function() return owner.view.title end, {font = "Large", align = "HorzCentred"})
    owner.live(page, 180, 150, 680, 32, function() return owner.view.subtitle end, {align = "HorzCentred"})
    owner.live(page, 180, 632, 680, 32, function() return owner.view.message end, {align = "HorzCentred", color = RED})
    owner.add_back(page)
end

local function add_row(parent, row, x, y, label_width, width)
    local id = row.id
    if row.press then return gui.button(parent, x + label_width, y, width, 44, row.label, owner.press(id)) end
    gui.label(parent, x, y, label_width, 44, row.label)
    x = x + label_width
    if row.change then
        owner.add_choice(parent, id, x, y, width)
    elseif row.set then
        local box = owner.add_input(parent, id, x, y, width, id == "code" and 5 or 16)
        if id == "code" then gui.on(box, gui.accepted, owner.press("join")) end
    else
        owner.live(parent, x, y, width, 44, owner.value(id), {align = "HorzCentred"})
    end
end

local function player_text(index)
    return function()
        local player = owner.view.players[index]
        return player.detail ~= "" and ("%s (%s)"):format(player.name, player.detail) or player.name
    end
end
local function result_text(index)
    return function()
        local result = owner.view.results[index]
        return ("%d. %s  %s"):format(index, result.time, result.name) -- a long name can only hide its own end
    end
end

local function add_lists(parent, x, y, result_x, result_y, step, font)
    for i, player in ipairs(owner.view.players) do
        owner.live(parent, x, y + (i - 1) * step, 380, step, player_text(i), {font = font, color = player.is_own and RED})
    end
    for i in ipairs(owner.view.results) do
        owner.live(parent, result_x, result_y + (i - 1) * step, 380, step, result_text(i), {font = font})
    end
end

function layouts.home(page)
    add_frame(page)
    for i, row in ipairs(owner.view.rows) do add_row(page, row, 210, 148 + i * 62, 220, 380) end
end

function layouts.room(page)
    add_frame(page)
    for i, row in ipairs(owner.view.rows) do add_row(page, row, 170, 152 + i * 62, 184, 262) end
    add_lists(page, 640, 214, 640, 424, 30)
end

-- The pictures of the tracks have another order than the tracks.
local PICTURES = {1, 5, 3, 4, 2, 6, 8, 7}
function layouts.vote(page)
    add_frame(page)
    for i, row in ipairs(owner.view.rows) do
        local x, y = 178 + (i - 1) % 4 * 170, 200 + math.floor((i - 1) / 4) * 150
        local id, picture = row.id, "Tracks image:Track" .. PICTURES[row.track]
        gui.picture_button(page, x, y, 160, 114, picture, picture, owner.press(id))
        owner.live(page, x, y + 112, 160, 24, function()
            local now = owner.row(id)
            return now.value and ("%s: %s"):format(now.label, now.value) or now.label
        end, {font = "Small", align = "HorzCentred"})
        if row.is_marked then gui.picture(page, x + 118, y + 14, 28, 28, "ChipRacer image:IconReady") end
    end
    add_lists(page, 200, 504, 540, 504, 21, "Small")
end

local function key(view)
    local parts = {view.back}
    for _, row in ipairs(view.rows) do
        local kind = row.press and "press" or row.change and "change" or row.set and "set" or ""
        parts[#parts + 1] = row.id .. row.label .. kind .. (row.is_marked and "marked" or "")
    end
    for _, player in ipairs(view.players or {}) do parts[#parts + 1] = player.is_own and "own" or "player" end
    parts[#parts + 1] = #(view.results or {})
    return table.concat(parts, "\n")
end

local function add_button(window)
    gui.picture_button(window, 24, 484, 75, 73, "ChipRacer image:RoundedMiniButton",
                       "ChipRacer image:RoundedMiniButtonHover", mp.open)
    gui.label(window, 12, 452, 150, 32, "Multiplayer")
end

owner = pages.new {
    game_page = function(menu) return menu.main end, add_button = add_button, background = "LanOption image:Background",
    layouts = layouts, key = key, back = mp.back,
}

local function show_page(view)
    if view and view.name == "leave" then return end -- the game has its own question in a race
    owner.show(view)
end

local show = hud.new()

local function fill(put)
    local now = mp.hud()
    if not now then return end
    local standings = now.standings or {}
    if #standings == 0 then hud.put_nametags(put, now.nametags) end -- names of karts would cover the list
    for i, message in ipairs(now.messages) do
        put("message" .. i, 12, 130 + i * 34, 1000, 32, message, {font = "LargeItalic", align = "HorzCentred"})
    end
    for i, entry in ipairs(standings) do
        local font, color = entry.is_own and "Large" or "LargeItalic", entry.is_own and "FFFFE040" or nil
        put("place" .. i, 192, 262 + i * 34, 440, 34, ("%d. %s"):format(entry.place, entry.name), {font = font, color = color})
        put("time" .. i, 642, 262 + i * 34, 160, 34, entry.detail, {font = font, color = color, align = "RightAligned"})
    end
end

return {
    show_page = show_page,
    show_hud = function(race) show(race, fill) end,
    -- The game does this in its own network games, too.
    turn_off_restart = function(race) gui.set_enabled(race.hud.restart_button, false) end,
}

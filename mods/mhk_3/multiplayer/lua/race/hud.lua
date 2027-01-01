-- The texts over an online race: names, messages and the places after the finish.

local mp = require "online.multiplayer"
local gui = require "games.mhk_3.ui.gui"
local hud = require "games.mhk_3.ui.hud"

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
        put("place" .. i, 192, 262 + i * 34, 440, 34, ("%d. %s"):format(entry.place, entry.name),
            {font = font, color = color})
        put("time" .. i, 642, 262 + i * 34, 160, 34, entry.detail, {font = font, color = color, align = "RightAligned"})
    end
end

return {
    show = function(race) show(race, fill) end,
    -- The game does this in its own network games, too.
    turn_off_restart = function(race) gui.set_enabled(race.hud.restart_button, false) end,
}

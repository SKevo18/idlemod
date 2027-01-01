-- The HUD of an online race. mod.gopatch adds the elements to Overlay.ini.

local mp = require "online.multiplayer"
local elements = require "engines.kart.elements"
local call = restomod.game.functions
local set_text, element, show = elements.set_text, elements.element, elements.show
local BLACK, RED = elements.BLACK, elements.RED

-- Numbers of elements in mod.gopatch
local TAGS, MESSAGES, STANDINGS = 7, 4, 8

local hud = {}

-- Runs before the game draws the HUD.
function hud.draw(track)
    local overlay, view = track.overlay, mp.hud()
    if overlay == nil then return end
    for i = 1, TAGS do
        elements.place_tag(overlay, "overlay:text:mp:tag" .. i, "mptag" .. i, view and view.nametags[i])
    end
    for i = 1, MESSAGES do set_text(overlay, "mpmessage" .. i, view and view.messages[i] or "") end
    local standings = view and view.standings
    show(overlay, "overlay:mpstandings", standings)
    for i = 1, STANDINGS do
        local line = standings and standings[i]
        set_text(overlay, "mpplace" .. i, line and ("%d. %s"):format(line.place, line.name) or "")
        set_text(overlay, "mptime" .. i, line and line.detail or "")
        for _, part in ipairs {"place", "time"} do
            elements.set_color(overlay, ("overlay:text:mp:%s%d"):format(part, i), line and line.is_own and RED or BLACK)
        end
    end
end

-- Changes the HUD and the menu of the track for a race with others. Its number of laps is always 3 in Text.ini, and the
-- game asks "Rennen neu starten?" for its button "Rennen beenden".
function hud.prepare(track, laps)
    local lap = element(track.overlay, "overlay:text:big:lap")
    local question = element(track.restart_question, "menu:securetext:restart")
    if lap then call.set_string(lap.text, "RUNDE [Lap Number]/" .. laps, 19 + #tostring(laps)) end
    if question then call.set_string(question.text, "RENNEN VERLASSEN?", 17) end
end

return hud

-- Names over the karts, news and the standings.
local mp = require "online.multiplayer"
local our = require "mod.session"
local hud = require "games.mhk_2.hud"

hud.on_draw(function(width, height)
    local shown = mp.hud()
    if not shown then return end
    local x_unit, y_unit = width / 800, height / 600
    for _, tag in ipairs(shown.nametags) do hud.nametag(tag.text, tag.x, tag.y, tag.distance) end
    for i, message in ipairs(shown.messages) do
        hud.write(message, width / 2, (100 + i * 28) * y_unit, 0.6, hud.MIDDLE)
    end
    for i, entry in ipairs(shown.standings or {}) do
        local y, font = (230 + i * 28) * y_unit, entry.is_own and "30px_orange" or nil
        hud.write(entry.place .. ".", 250 * x_unit, y, 0.6, hud.RIGHT, font)
        hud.write(entry.name, 262 * x_unit, y, 0.6, hud.LEFT, font)
        hud.write(entry.detail, 590 * x_unit, y, 0.6, hud.RIGHT, font)
    end
end)

-- Where the name of a player belongs, as x, y and the distance, or nil.
local function nametag(_, slot)
    local session = our.session
    if not session or not session.own then return end
    for _, puppet in pairs(session.puppets) do
        if puppet.slot == slot and not puppet.hidden then return hud.place_above(puppet.car) end
    end
end

return nametag

-- What the game knows about a kart or another object on the track.

local ffi = require "ffi"
local game = restomod.game

local item_numbers = {}
for i, item in ipairs(game.items) do item_numbers[item] = i end
local place, rotation = ffi.new("mhk_position"), ffi.new("mhk_rotation")

local kart = {}

function kart.place_of(object)
    object.entity.class_address.get_position(object.entity, place)
    return place.x, place.y, place.height
end

function kart.yaw_of(object)
    object.entity.class_address.get_yaw(object.entity, rotation)
    return rotation.yaw
end

function kart.count(powerups)
    return powerups.first ~= nil and tonumber(powerups.last - powerups.first) or 0
end

-- The position in game.items of what a kart holds, or 0.
function kart.held_item(of)
    local number = kart.count(of.picked)
    return number > 0 and item_numbers[game.item_of(of.picked.first[number - 1].name)] or 0
end

function kart.has_effect(of, name)
    for i = 0, kart.count(of.active) - 1 do
        if game.text(of.active.first[i].name) == name then return true end
    end
    return false
end

return kart

local mhk3, menu = restomod.game, restomod.menu
local scale = require("lib.scale")()

local ITEMS = {"turbo", "shield", "homing_rocket", "mine", "magnet", "shrinker", "froster", "weight", "soap"}
local ENDLESS_SHIELD = 1000 -- seconds, a normal shield has 9.5

local function player()
    local kart = mhk3.player()
    if not kart then menu.print("this works only in a race") end
    return kart
end

local infinite_items = menu.toggle("infinite_items", "Your items are never used up")
menu.choice("item", "Give yourself an item", ITEMS, function(name)
    local kart = player()
    if kart then mhk3.set_item(kart, mhk3.items[name]) end
end)
local invincible = menu.toggle("invincible", "Items of the others do not hurt you", function(on)
    local kart = mhk3.player()
    if not on and kart and kart.shield_time > 10 then kart.shield_time = 0.01 end
end)
local speed = menu.number("speed", "Speed of your kart", {min = 0.5, max = 2, step = 0.25, value = 1})
local rivals = menu.number("rivals", "Speed of the other karts", {min = 0.25, max = 2, step = 0.25, value = 1})
menu.action("last_lap", "Make this lap your last one", function()
    local kart = player()
    if not kart then return end
    local settings = mhk3.race().settings
    -- The laps that are left out count 0 seconds, which would be a record in a time trial.
    if settings.mode == 0 then return menu.print("not in a time trial") end
    if settings.mode == 2 then return menu.print("this race has no number of laps") end
    if kart.lap < 0 then return menu.print("cross the start line first") end
    kart.lap = math.max(kart.lap, settings.laps - 1)
end)

local zones = require "mod.zones" -- adds its commands after the ones above

local function scale_kart(kart, factor)
    for _, field in ipairs {"max_speed", "turbo_speed", "acceleration"} do
        scale(kart.number .. field, kart.parameters, field, factor)
    end
end

local last_item
restomod.on_frame(function()
    zones.remember_road()
    local kart = mhk3.player()
    if not kart then
        last_item = nil
        return
    end

    if kart.item ~= mhk3.items.none then
        last_item = kart.item
    elseif infinite_items.on and last_item and kart.finished == 0 then
        mhk3.set_item(kart, last_item)
    end

    -- Only the time of the shield, so there is no bubble. A shield from a box runs out as usual, and then this one
    -- begins again.
    if invincible.on and kart.shield_time == 0 then kart.shield_time = ENDLESS_SHIELD end

    scale_kart(kart, speed.value)
    for _, rival in ipairs(mhk3.rivals()) do scale_kart(rival, rivals.value) end
end)

local mhk4, menu = idlemod.game, idlemod.menu
local scale = require("games.scale")()

-- The other special items need the animations of their own driver and crash the game with another one.
local ITEMS = {"speed", "shield", "rocket", "freeze", "oil", "fake_box", "bananas", "mole_hole", "my_special",
               "health", "quad_damage", "hammer"}

local function player()
    local kart = mhk4.player()
    if not kart then menu.print("this works only in a race") end
    return kart
end

local infinite_items = menu.toggle("infinite_items", "Your items are never used up")
menu.choice("item", "Give yourself an item", ITEMS, function(name)
    local kart = player()
    if kart then kart.item = mhk4.items[name] or kart.special_item end
end)
local invincible = menu.toggle("invincible", "Items of the others do not hurt you")
local speed = menu.number("speed", "Speed of your kart", {min = 0.5, max = 3, step = 0.25, value = 1})
local rivals = menu.number("rivals", "Speed of the other karts", {min = 0.25, max = 2, step = 0.25, value = 1})

-- A track ends at invisible upright faces that put a kart back onto the road. The game has only this one kind, so a
-- fall zone is a face with no ground on one side, as at the sea in Dubai and at the river in Berlin.
local ZONE_STATES = {"off", "ignore", "solid"}
local reset_zones = menu.mode("reset_zones", "Borders on land: normal, not there, a wall", ZONE_STATES)
local fall_zones = menu.mode("fall_zones", "Borders at water and cliffs: same choices", ZONE_STATES)
local touch_wall = idlemod.func(mhk4.symbols.touch_wall)
local grounds

local function zone_state(contact)
    if reset_zones.state == fall_zones.state then return reset_zones.state end
    grounds = grounds or mhk4.grounds()
    for _, distance in ipairs{-1.5, 1.5} do -- about the length of a kart
        local x, z = contact.x + distance * contact.normal_x, contact.z + distance * contact.normal_z
        if not mhk4.has_ground(grounds, x, contact.y, z) then return fall_zones.state end
    end
    return reset_zones.state
end

-- This runs only while a kart touches a zone, and a normal zone moves the kart away at once.
idlemod.hook(mhk4.symbols.touch_reset_zone, function(original, settings, joint, contact)
    local is_zone_first = contact.a.object.surface == mhk4.surfaces.reset_zone
    local kart = (is_zone_first and contact.b or contact.a).object.kart
    local state = kart == mhk4.player() and zone_state(contact) or "off"
    if state == "solid" then return touch_wall(settings, joint, contact) end

    local reset = kart.reset
    original(settings, joint, contact)
    if state == "ignore" then kart.reset = reset end
    return joint
end)

-- Each kind of upgrade has a place that compares the price with the money and one that takes the price away. The
-- second one is followed by a jump for amounts below zero, which has to be taken now.
menu.toggle("free_shop", "Everything in the shop is free", idlemod.patches{
    {0x4809A9, "7D 0A", "EB 0A"}, {0x47FFA5, "29 86 9C 00 00 00 79 0A", "66 0F 1F 44 00 00 EB 0A"},
    {0x4809E9, "7D 0A", "EB 0A"}, {0x480063, "29 96 9C 00 00 00 79 0A", "66 0F 1F 44 00 00 EB 0A"},
    {0x480A2A, "7D 0A", "EB 0A"}, {0x48018C, "29 96 9C 00 00 00 79 0A", "66 0F 1F 44 00 00 EB 0A"},
    {0x480A6A, "7D 0A", "EB 0A"}, {0x4802AC, "29 96 9C 00 00 00 79 0A", "66 0F 1F 44 00 00 EB 0A"},
    {0x480AAA, "7D 0A", "EB 0A"}, {0x4803C8, "29 96 9C 00 00 00 79 0A", "66 0F 1F 44 00 00 EB 0A"},
    {0x480AEA, "7D 0A", "EB 0A"}, {0x4804E8, "29 96 9C 00 00 00 79 0A", "66 0F 1F 44 00 00 EB 0A"},
})
menu.action("money", "Get 1000 more, then open the shop again", function()
    local money = mhk4.money()
    if not money then return menu.print("choose a profile first") end
    mhk4.set_money(money + 1000)
end)
menu.action("win_race", "End the race as the winner", function()
    local kart = player()
    if not kart then return end
    -- The same as the command "win" of the game's own debug console. In the arena the last one alive wins.
    local mode = mhk4.race().settings.mode
    if mode == mhk4.modes.last_man_standing then
        for _, rival in ipairs(mhk4.rivals()) do rival.health = 0 end
        return
    end
    for _, rival in ipairs(mhk4.rivals()) do rival.finish_time = 3540 end
    -- Only a time race needs a good time. In the others it would be a record that nobody can beat.
    kart.finish_time = mode == mhk4.modes.time and 1 or 3500
    kart.finished = 1
end)

local last_item
local was_below = false
idlemod.on_frame(function()
    local kart = mhk4.player()
    if not kart then
        last_item, grounds, was_below = nil, nil, false
        return
    end

    -- Behind the ignored zones the ground ends, and the game lets a kart fall forever. No track goes below -1.
    local is_below = kart.y < -10
    if is_below and not was_below then kart.reset = 1 end
    was_below = is_below

    if kart.item ~= mhk4.items.none then
        -- The turbine of the frog counts down from three uses.
        local is_used_turbine = kart.item == mhk4.items.turbine_2 or kart.item == mhk4.items.turbine_1
        last_item = is_used_turbine and mhk4.items.turbine or kart.item
    elseif infinite_items.on and last_item and kart.finished == 0 then
        kart.item = last_item
    end

    if invincible.on then kart.shell_ticks = math.max(kart.shell_ticks, 100) end

    scale("speed", kart, "speed", speed.value)
    scale("force", kart, "force", speed.value)
    for _, rival in ipairs(mhk4.rivals()) do scale(rival.number, rival, "base_speed", rivals.value) end
end)

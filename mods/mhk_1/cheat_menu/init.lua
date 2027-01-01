local game, menu = restomod.game, restomod.menu

local infinite_items = menu.toggle("infinite_items", "Your items are never used up", function(on)
    if on then return end
    for _, kart in ipairs(game.players()) do game.set_uses(kart, 1) end
end)

menu.choice("item", "Give yourself an item", game.items, function(item)
    local karts = game.players()
    if #karts == 0 then return menu.print("There is no race yet") end
    for _, kart in ipairs(karts) do game.give(kart, item) end
end)

-- The siren uses the same counter, so this only adds 1 and takes it away again.
local shielded = {}
local invincible = menu.toggle("invincible", "No item has an effect on you", function(on)
    if on then return end
    for i, kart in ipairs(game.players()) do
        if shielded[i] and kart.invincible > 0 then kart.invincible = kart.invincible - 1 end
    end
    shielded = {}
end)

local speed = menu.number("speed", "Top speed of your kart", {min = 0.5, max = 3, step = 0.25, value = 1})

-- The opponents ask to use their item here. This only takes the argument off the stack.
menu.toggle("no_opponent_items", "Opponents never use their items", restomod.patches{
    {0x41E8BB, "E8 00 65 FF FF", "83 C4 04 66 90"},
    {0x41E966, "E8 55 64 FF FF", "83 C4 04 66 90"},
    {0x41ECFD, "E8 BE 60 FF FF", "83 C4 04 66 90"},
    {0x41ED17, "E8 A4 60 FF FF", "83 C4 04 66 90"},
})

restomod.on_frame(function()
    for i, kart in ipairs(game.players()) do
        -- An item with uses left comes back after a use, like the hammer. One left is enough and is easy to take back.
        if infinite_items.on then game.set_uses(kart, 2) end
        if invincible.on and kart.invincible <= 0 then
            kart.invincible, shielded[i] = 1, true
        end
        game.set_speed(i, kart, speed.value)
    end
end)

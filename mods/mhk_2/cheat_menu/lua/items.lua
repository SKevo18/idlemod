-- Items for the player, and no effect of those of the others.
local mhk2, menu = restomod.game, restomod.menu

-- The game empties the slot after a use, so the item comes back with the next picture.
local used = {}
local infinite_items = menu.toggle("infinite_items", "Your items are never used up", function() used = {} end)
mhk2.on_powerup(function(car, item)
    if infinite_items.on and car.is_player ~= 0 then used[car.number] = item end
end)

local items = {}
for id = 0, 7 do items[#items + 1] = mhk2.item_names[id] end
menu.choice("item", "Give yourself an item", items, function(name)
    local cars = mhk2.players()
    if #cars == 0 then return menu.print("There is no race yet") end
    for _, car in ipairs(cars) do car.held_item = mhk2.items[name] end
end)

-- The game checks here if a kart has a siren or a shield or was just set back. The new code does the same, but it
-- first checks if a player drives the kart.
menu.toggle("invincible", "No item has an effect on you", restomod.patches{
    {0x4310B1, "8B 86 48 02 00 00 83 F8 02 0F 84 FB 01 00 00 83 F8 03 0F 84 F2 01 00 00 83 BE 70 02 00 00 14 0F 84 E5 01 00 00",
               "8D 86 60 02 00 00 80 78 7C 00 75 0F 80 78 10 14 74 09 8A 40 E8 24 FE 3C 02 75 05 E9 EA 01 00 00 0F 1F 44 00 00"}, -- fake box
    {0x4312E3, "8B 86 48 02 00 00 83 F8 02 0F 84 F7 01 00 00 83 F8 03 0F 84 EE 01 00 00 83 BE 70 02 00 00 14 0F 84 E1 01 00 00",
               "8D 86 60 02 00 00 80 78 7C 00 75 0F 80 78 10 14 74 09 8A 40 E8 24 FE 3C 02 75 05 E9 E6 01 00 00 0F 1F 44 00 00"}, -- rocket
    {0x431507, "8B 86 48 02 00 00 83 F8 02 0F 84 84 01 00 00 83 F8 03 0F 84 7B 01 00 00 83 BE 70 02 00 00 14 0F 84 6E 01 00 00",
               "8D 86 60 02 00 00 80 78 7C 00 75 0F 80 78 10 14 74 09 8A 40 E8 24 FE 3C 02 75 05 E9 73 01 00 00 0F 1F 44 00 00"}, -- slime ball
    {0x4316BA, "8B 86 48 02 00 00 83 F8 02 0F 84 84 00 00 00 83 F8 03 74 7F 83 BE 70 02 00 00 14 74 76",
               "8D 86 60 02 00 00 80 78 7C 00 75 0F 80 78 10 14 74 09 8A 40 E8 24 FE 3C 02 75 02 EB 76"}, -- X field
    {0x43176E, "8B 86 48 02 00 00 83 F8 02 0F 84 2E 01 00 00 83 F8 03 0F 84 25 01 00 00 83 BE 70 02 00 00 14 0F 84 18 01 00 00",
               "8D 86 60 02 00 00 80 78 7C 00 75 0F 80 78 10 14 74 09 8A 40 E8 24 FE 3C 02 75 05 E9 1D 01 00 00 0F 1F 44 00 00"}, -- black hole
})

restomod.on_frame(function()
    for _, car in ipairs(mhk2.players()) do
        if used[car.number] and car.held_item == mhk2.items.none then car.held_item = used[car.number] end
        used[car.number] = nil
    end
end)

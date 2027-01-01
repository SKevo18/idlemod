local mha2, menu = restomod.game, restomod.menu

local function not_yet() menu.print("The game is still loading") end

-- The developers left a dialog with cheats in every room, such as "Nun hast du alle Objekte!". The key for it was F12.
mha2.enable_cheat_key()
menu.action("room_cheats", "Developer cheats for this room, also F12", function()
    local key = mha2.cheat_key()
    if not key or not mha2.room() then return not_yet() end
    key.pressed, key.pressed_at = 1, 1
end)

local names, numbers = {}, {}
for item = 0, 129 do
    if mha2.items[item] then
        names[#names + 1] = mha2.items[item]
        numbers[#numbers + 1] = item
    end
end

menu.choice("give_item", "Put an item into your inventory", names, function(_, position)
    if not mha2.take(numbers[position]) then not_yet() end
end)

menu.choice("remove_item", "Take an item out of your inventory", names, function(_, position)
    if not mha2.drop(numbers[position]) then not_yet() end
end)

-- The label and the curse are not real items, and the cheat of the developers leaves them out too.
menu.action("all_items", "Put all items into your inventory", function()
    for _, item in ipairs(numbers) do
        if item ~= 19 and item ~= 20 and not mha2.take(item) then return not_yet() end
    end
end)

menu.toggle("infinite_lives", "The ghosts in the maze do not cost a life", restomod.patches{{0x4135FA, "4A", "90"}})

-- Lets the clock of the game run ahead. It cannot run slower, because the game expects that it never goes back.
local speed = menu.number("game_speed", "Speed of the whole game", {min = 1, max = 5, step = 0.5})
local seen
restomod.on_frame(function()
    local clock = mha2.clock()
    if not clock then return end
    local passed = seen and clock.time - seen or 0
    if speed.value > 1 and passed > 0 and passed < 1000 then clock.time = clock.time + passed * (speed.value - 1) end
    seen = clock.time
end)

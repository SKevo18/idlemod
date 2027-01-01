local mha, menu = restomod.game, restomod.menu

local function not_yet() menu.print("The game is still loading") end

-- The developers left a dialog with cheats in every room, such as "You now have all objects you'll need here!". The key
-- for it was F12.
mha.enable_cheat_key()
menu.action("room_cheats", "Developer cheats for this room, also F12", function()
    local key = mha.cheat_key()
    if not key or not mha.room() then return not_yet() end
    key.pressed = 1
end)

menu.choice("give_item", "Put an item into your inventory", mha.items, function(_, position)
    if not mha.take(position - 1) then not_yet() end
end)

menu.choice("remove_item", "Take an item out of your inventory", mha.items, function(_, position)
    if not mha.drop(position - 1) then not_yet() end
end)

menu.action("all_items", "Put all items into your inventory", function()
    for item = 0, #mha.items - 1 do
        if not mha.take(item) then return not_yet() end
    end
end)

menu.choice("score", "Add points to your score", {"100", "1000", "5000"}, function(points)
    local score = mha.score()
    if not score then return not_yet() end
    mha.set_score(score.points + tonumber(points))
end)

-- Lets the clock of the game run ahead. It cannot run slower, because the game expects that it never goes back.
local speed = menu.number("game_speed", "Speed of the whole game", {min = 1, max = 5, step = 0.5})
local seen
restomod.on_frame(function()
    local clock = mha.clock()
    if not clock then return end
    local passed = seen and clock.time - seen or 0
    if speed.value > 1 and passed > 0 and passed < 1000 then clock.time = clock.time + passed * (speed.value - 1) end
    seen = clock.time
end)

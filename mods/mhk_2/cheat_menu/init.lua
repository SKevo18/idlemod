local mhk2, menu = restomod.game, restomod.menu

-- The order of these is the order in the menu.
require "mod.items"
require "mod.driving"

menu.toggle("no_opponent_items", "Opponents never use their items", restomod.patches{{0x43A5F4, "75 04", "EB 04"}})

menu.action("last_lap", "Go to the last lap of a championship race", function()
    local parameters, cars = mhk2.parameters(), mhk2.players()
    if #cars == 0 then return menu.print("There is no race yet") end
    -- The laps that were left out count 0 seconds, which would be a record in a time trial.
    if parameters.mode ~= 1 and parameters.mode ~= 3 then return menu.print("Only in a championship") end
    for _, car in ipairs(cars) do
        if car.state == 2 then car.laps = math.max(car.laps, 2) end
    end
end)

menu.action("unlock_all", "Open all classes and tracks for good", function()
    local parameters = mhk2.parameters()
    if not parameters then return menu.print("The game is still loading") end
    parameters.unlocked_class = math.max(parameters.unlocked_class, 2)
    parameters.championship_2_classes = bit.bor(parameters.championship_2_classes, 7)
end)

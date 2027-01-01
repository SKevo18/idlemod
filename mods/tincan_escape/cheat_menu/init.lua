local ffi = require "ffi"
local values = require "lib.values"
local tincan, menu = restomod.game, restomod.menu

menu.toggle("invincible", "Bots cannot catch you", restomod.patches{
    {0x40402C, "75 32", "EB 32"},   -- a bot steps on the robot
    {0x423C5A, "75 48", "90 90"},   -- the robot steps on a bot
})

menu.toggle("freeze_bots", "Bots do not move", restomod.patches{
    {0x404322, "75 1E", "EB 1E"},
})

-- This is the code for the steps of the robot, bots have their own. The edge of the level still stops it.
menu.toggle("walk_through_walls", "Arrow keys ignore walls and red fields", restomod.patches{
    {0x404430, "75 79", "90 90"},   -- wall
    {0x40445B, "74 4E", "90 90"},   -- red field
})

-- The level multiplies the milliseconds since the last picture by a constant that other code uses too, so it gets its
-- own one here.
local seconds = ffi.new("float[1]", 0.001)
local own_seconds = restomod.patches{{0x4327EC, "D8 0D A8 05 45 00", "D8 0D " .. values.to_code(seconds)}}
menu.number("game_speed", "Speed of all steps and animations", {min = 1, max = 4, step = 0.5}, function(value)
    seconds[0] = 0.001 * value
    own_seconds(value ~= 1)
end)

menu.action("skip_level", "Go on as if you had won this level", function()
    if not tincan.go_to_level() then menu.print("Only while you play a level") end
end)

local levels = {}
for i = 1, 55 do levels[i] = tostring(i) end
menu.choice("level", "Go to any level, first start a game", levels, function(_, number)
    if not tincan.go_to_level(number) then menu.print("Only while you play a level") end
end)

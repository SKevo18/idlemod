-- The game removes the dot of a rocket from the minimap when something happens to the driver who fired it. Here each
-- rocket gets its own dot for as long as it flies.
local mhk3 = restomod.game
local symbols = mhk3.symbols
local show, hide = restomod.func(symbols.show_dot), restomod.func(symbols.hide_dot)
local move = restomod.func(symbols.move_dot)

local FIRST_DOT, LAST_DOT = 6, 17 -- the game itself only uses the first six, one for each kart

restomod.hook(symbols.update_minimap, function(original, race)
    original(race)
    local dot = FIRST_DOT
    local function add(rocket)
        if rocket.rocket_flies == 0 or dot > LAST_DOT then return end
        show(race.hud, dot)
        move(race.hud, dot, rocket.rocket.x, rocket.rocket.z)
        dot = dot + 1
    end
    for i = 0, race.kart_count - 1 do add(race.karts[i]) end
    for _, rocket in ipairs(mhk3.extra_rockets) do add(rocket) end
    for unused = dot, LAST_DOT do hide(race.hud, unused) end
end)

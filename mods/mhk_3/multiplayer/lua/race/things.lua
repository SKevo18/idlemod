-- The items of a kart that stay in the world, such as its mine.

local mhk3 = restomod.game
local driving = require "games.mhk_3.races.driving"
local session = require "mod.session"
local vector_of = mhk3.vector_of

local move_object = restomod.func(mhk3.symbols.move_object)

local STEP = driving.STEP
local AWAY = -100                   -- the height of everything that is not in the world

-- In the order of their bits in mhk3_extra.things. The owner knows best whether they are still there.
local things = {
    {is_live = function(kart) return kart.mine.y ~= AWAY or kart.mine_delay ~= -1 end,
     clear = function(kart)
         kart.mine_delay = -1
         kart.mine = vector_of(0, AWAY, 0)
         move_object(kart.mine_object, kart.mine)
     end},
    {is_live = function(kart) return kart.magnet.y ~= AWAY or kart.magnet_delay ~= -1 end,
     clear = function(kart)
         kart.magnet_delay = -1
         kart.magnet = vector_of(0, AWAY, 0)
         move_object(kart.magnet_object, kart.magnet)
     end},
    {is_live = function(kart) return kart.rocket_flies ~= 0 or kart.rocket_active ~= 0 end,
     clear = function(kart)
         kart.rocket_flies, kart.rocket_active, kart.rocket_target, kart.rocket_delay = 0, 0, -1, -1
     end},
    {is_live = function(kart) return kart.froster_time ~= 0 end,
     clear = function(kart)
         kart.froster_time = 0
         kart.froster = vector_of(0, AWAY, 0)
     end},
    {is_live = function(kart) return kart.shrinker_time ~= 0 end,
     clear = function(kart)
         kart.shrinker_time = 0
         kart.shrinker = vector_of(0, AWAY, 0)
     end},
    {is_live = function(kart) return kart.shield_time ~= 0 end,
     clear = function(kart) kart.shield_time = math.min(kart.shield_time, STEP / 2) end},
}
things.AWAY = AWAY
things.mine, things.rocket = things[1], things[3]
things.shots = {froster = things[4], shrinker = things[5]} -- by the effect of their hit

-- A shot ends at the kart that it hits. Nobody says whose shot it was, so it is the nearest one.
function things.end_shot(name, victim)
    local shot, nearest, least = things.shots[name], nil, nil
    for number = 0, session.current.game.kart_count - 1 do
        local kart = session.current.game.karts[number]
        local at, to = kart[name], victim.position
        local distance = (at.x - to.x) ^ 2 + (at.y - to.y) ^ 2 + (at.z - to.z) ^ 2
        if number ~= victim.number and shot.is_live(kart) and (not least or distance < least) then
            nearest, least = kart, distance
        end
    end
    if nearest then shot.clear(nearest) end
end

return things

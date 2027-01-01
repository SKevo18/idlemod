-- The online race of the moment, which the other files share, and the numbers of its karts.

-- The field current is there from adapter.start() until the race is unloaded: {race, run, puppets, game, ...}. The run
-- is the race for races.start.
local session = {}

-- The own kart is number 0, because the game shows it on the minimap and follows it with the camera.
function session.number_of(slot)
    local own = session.current.race.local_slot
    return slot == own and 0 or slot < own and slot or slot - 1
end
function session.slot_of(number)
    local own = session.current.race.local_slot
    return number == 0 and own or number < own and number or number + 1
end

function session.kart_of(slot) return session.current.game.karts[session.number_of(slot)] end

return session

-- The online race of the moment, which the other files share.

local races = require "games.mhk_4.races"

local our = {
    session = nil, -- the race for races.start, until the game is back in its menu
}

-- The race of the game if it is one of ours
function our.race() return races.running(our.session) end

function our.puppet_slot(kart)
    if our.race() and kart.number ~= our.session.player then return kart.number + 1 end
end

return our

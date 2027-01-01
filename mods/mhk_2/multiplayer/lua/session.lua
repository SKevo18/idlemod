-- The race of the moment, which the other files of this mod share.
local values = require "lib.values"

-- The session goes from the start of a race until the game is back in the menu, and is nil at any other time.
--   race         the race of the shared code, with the slots of the players
--   phase, going, leaving, time    for the adapter in init.lua
--   laps, first_lap     how many laps there are, and the number with which the game starts to count
--   karts        the number of the kart for each slot
--   own          the kart of the player, as soon as the track is loaded
--   puppets      {car, slot, state, hidden, animation} by the address of the kart, for the karts of the others
--   hits         the kinds of hits by the number of their message
--   saved        the parameters of the game before the race
local our = {session = nil}

function our.puppet_of(car) return our.session and our.session.puppets[values.address(car)] end

return our

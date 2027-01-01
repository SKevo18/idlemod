-- The time trial of the moment, which the other files share.

local races = require "games.mhk_4.races"

local our = {
    PLAYER = 1, GHOST = 2, -- places in the list of karts

    -- The time trial that runs now. It is a race for races.start with more fields that are new for each attempt.
    -- They are clock, samples, lap_times, lap_start, is_done, the parts of the ghost for the picture, and next, the
    -- state that the ghost drives to. The driver of the ghost stays the same.
    trial = nil,
}

-- The race of the game if it is this time trial
function our.race() return races.running(our.trial) end

return our

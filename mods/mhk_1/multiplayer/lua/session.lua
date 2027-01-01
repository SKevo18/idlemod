-- The online race of the moment. The other files read and change these fields.

local values = require "lib.values"
local game = restomod.game

local session = {
    race = nil,             -- what start() got, or nil without an online race
    puppets = nil,          -- the karts of the others, by address of the kart and by negative slot
    going = false,          -- go() was called
    released = false,       -- the track got its time for the start
    leaving = false,        -- leave() was called
    track_seen = false,
    track_prepared = false, -- its HUD and its question have the texts of the race
    finish_time = nil,      -- seconds since the start
}

function session.begin(race)
    session.race, session.puppets = race, {}
    session.going, session.released, session.leaving = false, false, false
    session.track_seen, session.track_prepared, session.finish_time = false, false, nil
end

-- The track of the race, or nil while there is none.
function session.track()
    if session.race then return game.track() end
end

-- The own kart. After the finish a computer kart drives on for it.
function session.own_kart()
    local track = session.track()
    if not track then return end
    if track.replacements[0] ~= nil then return track.replacements[0] end
    if track.players[0] ~= nil then return track.players[0] end
end

function session.is_own(kart)
    local own = session.own_kart()
    return own ~= nil and kart == own
end

function session.puppet_of(kart) return session.race and session.puppets[values.address(kart)] end

return session

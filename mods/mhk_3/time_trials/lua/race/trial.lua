-- The time trial of the moment, which the other files share.

-- The field planned is what the player chose on the page: {name, puppet, states, times, grounds}, or an empty table
-- without a ghost. It stays for "Rennen neu starten".
--
-- The field current is the time trial that is on the track, also one that the menu of the game started: {game, samples,
-- ghost, next}. The ghost is planned or nil, and next is the state that it drives to.
local trial = {
    PLAYER = 0, GHOST = 1,          -- numbers of the karts
}

-- Runs a function of the game that must not see the ghost.
function trial.without_ghost(original, game)
    local count, current = game.kart_count, trial.current
    if current and current.ghost and current.game == game then game.kart_count = 1 end
    original(game)
    game.kart_count = count
end

return trial

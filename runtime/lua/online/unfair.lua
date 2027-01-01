-- Public leaderboards and lobbies need the rules of the game. This gives the text for what breaks them now, or nil. The
-- texts are cheat, and values with a place for the title of a mod whose values the player has changed in the app.

local settings = require "restomod.settings"

return function(has_cheat, texts)
    if has_cheat then return texts.cheat end
    local title = settings.unfair[1]
    return title and texts.values:format(title)
end

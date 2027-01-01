-- Moorhuhn Kart Extra XXL.
local game = require("engines.kart")("Moorhuhn Kart Extra XXL", require "games.mhk_1.symbols")

-- The drivers, as in the .ini files and the menus of the game, and what the menus call the tracks. The order is the one
-- of internal/multiplayer/games/mhk_1.json. Track n is "Track:n" in the .ini files.
game.drivers = {"Moorhuhn", "Lesshuhn", "Moorfrosch", "Pumpkin", "Schneemann"}
game.track_names = {"Kritzelklotz", "Kartbahn", "Luna", "Dockland", "Boooh!", "Outdoor", "Wüste",
                    "Canyon", "Eis", "Vulkan"}

return game

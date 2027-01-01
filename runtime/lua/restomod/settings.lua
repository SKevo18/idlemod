-- What the user chose in the app. The app writes it into a file for each start, which has these fields:
--
--   game          the ID of the game
--   values        the changed values of each mod by its ID
--   unfair        the titles of the active mods whose changed values are unfair in public races
--   setup         a text that describes all active mods for the server of the leaderboards (internal/setup)

local core = require "restomod.core"
local json = require "lib.json"

local settings = {}

local function read(path)
    local file = path ~= "" and io.open(path, "rb")
    if not file then return {} end
    local ok, value = pcall(json.decode, file:read("*a"))
    file:close()
    return ok and type(value) == "table" and value or {}
end

local chosen = read(core.settings)
settings.game = chosen.game
settings.unfair = type(chosen.unfair) == "table" and chosen.unfair or {}
settings.setup = type(chosen.setup) == "string" and chosen.setup or ""

-- The values of the mod in a folder. What the user did not change has the default of its config.json.
function settings.of(folder)
    local values = {}
    for _, setting in ipairs(read(folder .. "\\config.json").settings or {}) do values[setting.id] = setting.default end
    local changed = type(chosen.values) == "table" and chosen.values[folder:match("[^\\/]+$")] or {}
    for id, value in pairs(changed) do values[id] = value end
    return values
end

return settings

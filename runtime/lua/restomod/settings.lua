-- What the user chose in the app. For each start, the app writes a file with two fields: values has the changed values
-- of each mod by its ID, and unfair has the titles of the active mods whose changed values are unfair in public races.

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
settings.unfair = type(chosen.unfair) == "table" and chosen.unfair or {}

-- The values of the mod in a folder. What the user did not change has the default of its config.json.
function settings.of(folder)
    local values = {}
    for _, setting in ipairs(read(folder .. "\\config.json").settings or {}) do values[setting.id] = setting.default end
    local changed = type(chosen.values) == "table" and chosen.values[folder:match("[^\\/]+$")] or {}
    for id, value in pairs(changed) do values[id] = value end
    return values
end

return settings

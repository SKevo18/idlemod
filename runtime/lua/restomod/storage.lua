-- Data that stays between the starts of a game. All games share the names.

local core = require "restomod.core"
local json = require "lib.json"

local storage = {}

local function path_of(name)
    if not name:find("^[%w_]+$") then error(("bad name %q for saved data"):format(name), 3) end
    return core.data_dir .. name .. ".json"
end

-- Keeps a table of texts, numbers and lists.
function storage.save(name, value)
    local file = assert(io.open(path_of(name), "wb"))
    file:write(json.encode(value))
    file:close()
end

-- Returns the table, or an empty one.
function storage.load(name)
    local file = io.open(path_of(name), "rb")
    if not file then return {} end
    local ok, value = pcall(json.decode, file:read("*a"))
    file:close()
    return ok and type(value) == "table" and value or {}
end

return storage

-- Talks to the server that keeps the ghosts (cmd/ghost-server). An answer goes to handler(result), and if there is none,
-- handler(nil, code) gets a code of ghosts/texts.lua.

local json = require "lib.json"

local DEFAULT = "https://time-trials-og.moorhuhn.online"

local server = {}

local chosen -- the address that the player has set, or nil

function server.choose(address) chosen = address end
function server.address() return ((os.getenv("RESTOMOD_GHOST_SERVER") or chosen or DEFAULT):gsub("/+$", "")) end

local function escape(text) return (text:gsub("[^%w%-_%.~]", function(c) return ("%%%02X"):format(c:byte()) end)) end

local function url(path, values)
    local query = {}
    for name, value in pairs(values or {}) do query[#query + 1] = name .. "=" .. escape(tostring(value)) end
    return server.address() .. path .. (#query > 0 and "?" .. table.concat(query, "&") or "")
end

local function to_table(body)
    local ok, value = pcall(json.decode, body)
    return ok and type(value) == "table" and next(value) ~= nil and value or nil
end
local function to_bytes(body) return body end

local function ask(method, path, values, body, read, handler)
    restomod.http(method, url(path, values), body, function(status, answer)
        if not status then
            restomod.log("no answer from the ghost server: %s", answer)
            return handler(nil, "lost")
        end
        local result = status >= 200 and status < 300 and read(answer)
        if result then return handler(result) end
        restomod.log("the ghost server answered %d", status)
        handler(nil, (to_table(answer) or {}).error or "server")
    end)
end

-- The result is a table.
function server.get(path, values, handler) ask("GET", path, values, nil, to_table, handler) end
function server.post(path, values, body, handler) ask("POST", path, values, body, to_table, handler) end

-- The result is a string with the bytes.
function server.download(path, handler) ask("GET", path, nil, nil, to_bytes, handler) end

return server

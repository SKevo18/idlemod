-- One leaderboard of the server. It only loads the entries that a game shows.

local server = require "online.ghosts.server"
local text = require "lib.text"

local PAGE = 50 -- entries that load at once

local leaderboard = {MAX_NAME = 16}

local function is_whole(value, lowest, highest)
    return type(value) == "number" and value % 1 == 0 and value >= lowest and value <= highest
end

-- An entry of the server, or nil if a game could not show it.
local function to_entry(value, drivers)
    if type(value) ~= "table" or type(value.name) ~= "string" or type(value.address) ~= "string"
        or not is_whole(value.id, 1, 2 ^ 53) or not is_whole(value.rank, 1, 2 ^ 53)
        or not is_whole(value.time, 1, 2 ^ 32 - 1) or not is_whole(value.driver, 1, drivers) then return end
    return {id = value.id, rank = value.rank, name = text.clean(value.name, leaderboard.MAX_NAME),
            code = value.address:sub(1, 8), time = text.clock(value.time / 1000), milliseconds = value.time,
            driver = value.driver}
end

-- The board has the fields game, track, class and laps. The options are all, which shows all runs and not only the best
-- one of each player, the number of drivers, is_ghost(entry) and press(entry). The list is what a view has (init.lua), and
-- list.problem is a code of texts.lua or nil.
function leaderboard.new(board, options)
    local pages, has_failed = {}, false
    local list = {version = 0}

    local function load(page)
        pages[page] = {}
        local values = {all = options.all and 1 or 0, from = page * PAGE, limit = PAGE}
        for name, value in pairs(board) do values[name] = value end
        server.get("/api/runs", values, function(answer, problem)
            list.version = list.version + 1
            if not answer or type(answer.runs) ~= "table" or not is_whole(answer.total, 0, 2 ^ 53) then
                has_failed, list.problem = true, problem or "server"
                return
            end
            list.total = answer.total
            for i, value in ipairs(answer.runs) do pages[page][i] = to_entry(value, options.drivers) end
        end)
    end

    function list.get(i)
        if i < 1 or list.total and i > list.total then return end
        local page = math.floor((i - 1) / PAGE)
        if not pages[page] and not has_failed then load(page) end
        local entry = pages[page] and pages[page][(i - 1) % PAGE + 1]
        if entry then entry.is_ghost = options.is_ghost(entry) end
        return entry
    end

    function list.press(i)
        local entry = list.get(i)
        if entry then options.press(entry) end
    end

    list.get(1)
    return list
end

return leaderboard

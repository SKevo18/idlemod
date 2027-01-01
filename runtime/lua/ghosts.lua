-- Time trials against the ghosts of other players, with leaderboards on a server (internal/ghosts). It works with every
-- game that has an adapter, which is a table with these fields:
--
--   id            ID of the game, also on the server
--   drivers, tracks, classes      names in the language of the game, in the order of internal/multiplayer/games
--   laps          list of the numbers of laps that a time trial can have
--   default_class, default_laps   the position of a class, and a number of laps
--   language      "de" or "en"
--   format        what recording.format (ghosts/recording.lua) returns for the samples of this game
--   phase()       "menu" while the menus of the game can start a time trial, otherwise something else
--   start(run, ghost)     starts a time trial. run has the positions track, class and driver, and the number of laps. The
--                 ghost is nil or {name, driver, time, samples, lap_times}, with the time in milliseconds. Its samples went
--                 through the limits of the format.
--   menu(view)    shows a screen with the game's own menus, once for each picture while the phase is "menu". The view is nil
--                 while the screen is closed.
--
-- The adapter calls ghosts.finished(run, samples) when the player is through the finish of a time trial, also of one that
-- the menus of the game started. This run also has time and lap_times, in milliseconds. It can be submitted until the next
-- one is finished.
--
-- The game has a button that calls ghosts.open(), and its Escape and its button for going back call ghosts.back(). A view
-- has these fields:
--
--   name          "ghosts"
--   key           a text that changes with everything else in the view, except for the list
--   title, message (can be nil), back (label of the button for going back)
--   rows          a list of {id, label, value, track, class, driver} with functions like in multiplayer.lua. The IDs are name,
--                 driver, track, class, laps, show, submit and alone. Some of them can be missing.
--   list          the leaderboard. list.total is the number of its entries, or nil until the server has answered.
--                 list.get(i) returns {rank, name, code, time, driver, is_ghost} or nil if this entry is not there yet, which
--                 also makes it load. So a game only asks for the entries that it shows. list.press(i) starts a race against
--                 the ghost. list.version changes when there are new entries, and another list table is another leaderboard.

local all_texts = require "ghosts.texts"
local json = require "json"
local parts = require "view"

local DEFAULT_SERVER = "https://ghosts.moorhuhn.online"
local PAGE = 50 -- entries that load at once
local MAX_NAME = 16

local ghosts = {}

local adapter, saved, texts
local is_open, message, list = false, nil, nil
local unsent       -- the last run that nobody has submitted yet, {run, recording}
local current      -- the ghost of the time trial that runs now
local is_loading = false

local function server() return ((os.getenv("IDLEMOD_GHOST_SERVER") or saved.server or DEFAULT_SERVER):gsub("/+$", "")) end

local function save() idlemod.save("ghosts", saved) end

local function escape(text) return (text:gsub("[^%w%-_%.~]", function(c) return ("%%%02X"):format(c:byte()) end)) end

local function url(path, values)
    local query = {}
    for name, value in pairs(values or {}) do query[#query + 1] = name .. "=" .. escape(tostring(value)) end
    return server() .. path .. (#query > 0 and "?" .. table.concat(query, "&") or "")
end

-- Calls handler(answer) with a table or the bytes, or handler(nil, text for the player).
local function ask(method, address, body, handler, wants_bytes)
    idlemod.http(method, address, body, function(status, answer)
        if not status then
            idlemod.log("no answer from the ghost server: %s", answer)
            return handler(nil, texts.lost)
        end
        local is_good = status >= 200 and status < 300
        if is_good and wants_bytes then return handler(answer) end
        local ok, value = pcall(json.decode, answer)
        if not ok or type(value) ~= "table" then value = {} end
        if is_good and next(value) ~= nil then return handler(value) end
        idlemod.log("the ghost server answered %d", status)
        handler(nil, texts.errors[value.error] or texts.errors.server)
    end)
end

local function choice()
    saved.choices[adapter.id] = saved.choices[adapter.id] or {}
    return saved.choices[adapter.id]
end

local function board()
    local chosen = choice()
    return {game = adapter.id, track = chosen.track, class = chosen.class, laps = chosen.laps}
end

local function is_whole(value, lowest, highest)
    return type(value) == "number" and value % 1 == 0 and value >= lowest and value <= highest
end

-- An entry of the server, or nil if a game could not show it.
local function to_entry(value)
    if type(value) ~= "table" or type(value.name) ~= "string" or type(value.address) ~= "string"
        or not is_whole(value.id, 1, 2 ^ 53) or not is_whole(value.rank, 1, 2 ^ 53)
        or not is_whole(value.time, 1, 2 ^ 32 - 1) or not is_whole(value.driver, 1, #adapter.drivers) then return end
    return {id = value.id, rank = value.rank, name = parts.clean(value.name, MAX_NAME), code = value.address:sub(1, 8),
            time = parts.clock(value.time / 1000), milliseconds = value.time, driver = value.driver}
end

local race

local function new_list()
    local of, shows_all, pages, has_failed = board(), choice().all, {}, false
    local new = {version = 0}

    local function load(page)
        pages[page] = {}
        local values = {all = shows_all and 1 or 0, from = page * PAGE, limit = PAGE}
        for name, value in pairs(of) do values[name] = value end
        ask("GET", url("/api/runs", values), nil, function(answer, problem)
            new.version = new.version + 1
            if not answer or type(answer.runs) ~= "table" or not is_whole(answer.total, 0, 2 ^ 53) then
                has_failed, new.problem = true, problem or texts.errors.server
                return
            end
            new.total = answer.total
            for i, value in ipairs(answer.runs) do pages[page][i] = to_entry(value) end
        end)
    end

    function new.get(i)
        if i < 1 or new.total and i > new.total then return end
        local page = math.floor((i - 1) / PAGE)
        if not pages[page] and not has_failed then load(page) end
        local entry = pages[page] and pages[page][(i - 1) % PAGE + 1]
        if entry then entry.is_ghost = current ~= nil and current.id == entry.id end
        return entry
    end

    function new.press(i)
        local entry = new.get(i)
        if entry then race(of, entry) end
    end

    new.get(1)
    return new
end

local function refresh() list = new_list() end

-- Changes the choice of the player and loads what belongs to it.
local function choose(name, value)
    choice()[name] = value
    save()
    message = nil
    refresh()
end

local function is_online()
    local multiplayer = package.loaded.multiplayer
    return type(multiplayer) == "table" and (multiplayer.session.lobby or multiplayer.session.race) ~= nil
end

local function start(run, ghost)
    if is_online() then
        message = texts.online
        return
    end
    message, current = nil, ghost
    local ok, problem = xpcall(function() adapter.start(run, ghost) end, debug.traceback)
    if not ok then
        idlemod.log("error in start of the ghosts mod: %s", problem)
        message, current = texts.broken, nil
    end
end

local function run_of_player(of)
    return {track = of.track, class = of.class, laps = of.laps, driver = saved.drivers[adapter.id]}
end

-- Loads the recording of an entry and starts a time trial against it.
function race(of, entry)
    if is_loading then return end
    is_loading, message = true, texts.loading
    ask("GET", url("/api/runs/" .. entry.id), nil, function(bytes, problem)
        is_loading, message = false, problem
        if not bytes or not is_open or adapter.phase() ~= "menu" then return end
        local samples, rest = adapter.format.decode(bytes, {track = of.track, class = of.class, laps = of.laps,
                                                            driver = entry.driver, time = entry.milliseconds})
        if not samples then
            idlemod.log("the recording of run %d does not work: %s", entry.id, rest)
            message = texts.broken
            return
        end
        start(run_of_player(of), {id = entry.id, name = entry.name, driver = entry.driver, time = entry.milliseconds,
                                  samples = samples, lap_times = rest})
    end, true)
end

-- The ghost of the time trial that runs now, or nil.
function ghosts.current() return current end

-- Whether the last run is still there to submit.
function ghosts.has_run() return unsent ~= nil end

-- What the last answer of the server was, as a text for the player, or nil.
function ghosts.message() return message end

-- The name that the player typed for the high scores of the game. It counts until they choose one for the ghosts.
function ghosts.suggest_name(name)
    if saved.name ~= "" then return end
    saved.name = parts.clean(name, MAX_NAME)
    save()
end

function ghosts.submit()
    if not unsent or is_loading then return end
    if saved.name == "" then
        message = texts.needs_name
        return
    end
    local sent, run = unsent, unsent.run
    -- The server does not look into recordings, and one that does not work would stay on the leaderboard.
    local samples, reason = adapter.format.decode(sent.recording, run)
    if not samples then
        idlemod.log("the last run cannot be submitted: %s", reason)
        unsent, message = nil, texts.broken
        return
    end
    is_loading, message = true, texts.loading
    ask("POST", url("/api/runs", {game = adapter.id, track = run.track, class = run.class, laps = run.laps, driver = run.driver,
                                  time = run.time, name = saved.name}), sent.recording, function(answer, problem)
        is_loading = false
        message = answer and texts.sent:format(tonumber(answer.rank) or 0) or problem
        if not answer then return end
        if unsent == sent then unsent = nil end
        local chosen = choice()
        chosen.track, chosen.class, chosen.laps = run.track, run.class, run.laps
        refresh()
    end)
end

function ghosts.finished(run, samples)
    local ok, recording = xpcall(function() return adapter.format.encode(run, samples) end, debug.traceback)
    if not ok then return idlemod.log("error in the recording of a time trial: %s", recording) end
    unsent = {run = run, recording = recording}
    message = nil
    idlemod.log("time trial finished: track %d, class %d, %d laps, %.2f s, %d bytes", run.track, run.class, run.laps,
                run.time / 1000, #recording)
end

-- Opens the screen, for a leaderboard if the game knows which one the player looked at.
function ghosts.open(track, class, laps)
    local chosen = choice()
    chosen.track, chosen.class, chosen.laps = track or chosen.track, class or chosen.class, laps or chosen.laps
    is_open, message = true, nil
    refresh()
end

function ghosts.back() is_open, message = false, nil end

local function position_of(value, values)
    for i, other in ipairs(values) do
        if other == value then return i end
    end
    return 1
end

local function view()
    local chosen, driver = choice(), saved.drivers[adapter.id]
    local rows = {
        parts.input("name", texts.name, MAX_NAME, function() return saved.name end, function(value)
            saved.name = parts.clean(value, MAX_NAME)
            save()
        end),
        parts.choice("driver", texts.driver, #adapter.drivers, driver, adapter.drivers[driver], function(n)
            saved.drivers[adapter.id] = n
            save()
        end),
        parts.choice("track", texts.track, #adapter.tracks, chosen.track, adapter.tracks[chosen.track], function(n)
            choose("track", n)
        end),
    }
    rows[2].driver, rows[3].track = driver, chosen.track
    if #adapter.classes > 1 then
        rows[#rows + 1] = parts.choice("class", texts.class, #adapter.classes, chosen.class, adapter.classes[chosen.class],
                                       function(n) choose("class", n) end)
        rows[#rows].class = chosen.class
    end
    if #adapter.laps > 1 then
        rows[#rows + 1] = parts.choice("laps", texts.laps, #adapter.laps, position_of(chosen.laps, adapter.laps),
                                       tostring(chosen.laps), function(n) choose("laps", adapter.laps[n]) end)
    end
    rows[#rows + 1] = parts.choice("show", texts.show, 2, chosen.all and 2 or 1, chosen.all and texts.all or texts.best,
                                   function(n) choose("all", n == 2) end)
    if unsent then
        local run = unsent.run
        rows[#rows + 1] = {id = "submit", label = texts.submit, press = ghosts.submit,
                           value = ("%s %s"):format(adapter.tracks[run.track], parts.clock(run.time / 1000))}
    end
    rows[#rows + 1] = {id = "alone", label = texts.alone, press = function() start(run_of_player(board())) end}

    local shown = message or list.problem or (not list.total and texts.loading) or (list.total == 0 and texts.empty) or nil
    return {name = "ghosts", title = texts.title, back = texts.back, message = shown, rows = rows, list = list,
            key = (shown or "") .. "\n" .. parts.key_of_rows(rows)}
end

local was_menu = false

local function on_frame()
    local is_menu = adapter.phase() == "menu"
    if is_menu then
        if not was_menu then
            current = nil
            if is_open then refresh() end
        end
        adapter.menu(is_open and view() or nil)
    end
    was_menu = is_menu
end

-- Starts the mod of a game.
function ghosts.run(game_adapter)
    adapter = game_adapter
    texts = all_texts[adapter.language]
    saved = idlemod.load("ghosts")
    saved.drivers = type(saved.drivers) == "table" and saved.drivers or {}
    saved.choices = type(saved.choices) == "table" and saved.choices or {}
    if type(saved.name) ~= "string" then
        local online = idlemod.load("multiplayer").name
        saved.name = type(online) == "string" and online or ""
    end
    if not adapter.drivers[saved.drivers[adapter.id]] then saved.drivers[adapter.id] = 1 end
    local chosen = choice()
    if not adapter.tracks[chosen.track] then chosen.track = 1 end
    if not adapter.classes[chosen.class] then chosen.class = adapter.default_class end
    if adapter.laps[position_of(chosen.laps, adapter.laps)] ~= chosen.laps then chosen.laps = adapter.default_laps end

    idlemod.menu.text("ghost_server", "Server for ghosts, as https://example.com", server(), function(value)
        if not value:find("^https?://[^/]+") then error("the server has to look like https://example.com", 0) end
        saved.server = value
        save()
        if is_open then refresh() end
    end)
    idlemod.on_frame(on_frame)
end

return ghosts

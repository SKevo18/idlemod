-- Time trials against the ghosts of other players, with leaderboards on a server (internal/ghosts). It works with every
-- game that has an adapter, which is a table with these fields:
--
--   id            ID of the game, also on the server
--   drivers, tracks, classes      names in the language of the game, in the order of internal/multiplayer/games
--   laps          list of the numbers of laps that a time trial can have
--   default_class, default_laps   the position of a class, and a number of laps
--   language      "de" or "en"
--   format        what recording.format (recording.lua) returns for the samples of this game
--   phase()       "menu" while the menus of the game can start a time trial, otherwise something else
--   start(run, ghost)     starts a time trial. run has the positions track, class and driver, and the number of laps. The
--                 ghost is nil or {name, driver, time, samples, lap_times}, with the time in milliseconds. Its samples went
--                 through the limits of the format.
--   menu(view)    shows a screen with the game's own menus, once for each picture while the phase is "menu". The view is nil
--                 while the screen is closed.
--
-- The adapter calls ghosts.started() when a time trial starts, also one that the menus of the game or a restart began, and
-- ghosts.finished(run, samples) when the player is through the finish. This run also has time and lap_times, in
-- milliseconds. It goes to the server by itself, unless the player has turned that off. Then they can submit it until the
-- next one is finished. ghosts.news() is a text about that for the HUD of the track, or nil.
--
-- The game has a button that calls ghosts.open(), and its Escape and its button for going back call ghosts.back(). A view
-- has these fields:
--
--   name          "ghosts"
--   key           a text that changes with everything else in the view, except for the list
--   title, message (can be nil), back (label of the button for going back)
--   rows          a list of {id, label, value, track, class, driver} with functions like in online/multiplayer. The IDs are name,
--                 driver, track, class, laps, show, upload, submit and alone. Some of them can be missing.
--   list          the leaderboard. list.total is the number of its entries, or nil until the server has answered.
--                 list.get(i) returns {rank, name, code, time, driver, is_ghost} or nil if this entry is not there yet, which
--                 also makes it load. So a game only asks for the entries that it shows. list.press(i) starts a race against
--                 the ghost. list.version changes when there are new entries, and another list table is another leaderboard.

local all_texts = require "online.ghosts.texts"
local leaderboard = require "online.ghosts.leaderboard"
local make_runs = require "online.ghosts.runs"
local parts = require "online.rows"
local server = require "online.ghosts.server"
local text = require "lib.text"

local MAX_NAME = leaderboard.MAX_NAME

local ghosts = {}

local adapter, saved, texts, runs
local is_open, message, list = false, nil, nil
local current      -- the ghost of the time trial that runs now
local is_loading = false

local function save() restomod.save("ghosts", saved) end

local function text_of(problem) return texts.errors[problem] or texts.errors.server end

local function choice()
    saved.choices[adapter.id] = saved.choices[adapter.id] or {}
    return saved.choices[adapter.id]
end

local function board()
    local chosen = choice()
    return {game = adapter.id, track = chosen.track, class = chosen.class, laps = chosen.laps}
end

local race

local function refresh()
    local of = board()
    list = leaderboard.new(of, {
        all = choice().all, drivers = #adapter.drivers,
        is_ghost = function(entry) return current ~= nil and current.id == entry.id end,
        press = function(entry) race(of, entry) end,
    })
end

-- Changes the choice of the player and loads what belongs to it.
local function choose(name, value)
    choice()[name] = value
    save()
    message = nil
    refresh()
end

local function is_online()
    local multiplayer = package.loaded["online.multiplayer"]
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
        restomod.log("error in start of the ghosts mod: %s", problem)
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
    server.download("/api/runs/" .. entry.id, function(bytes, problem)
        is_loading, message = false, problem and text_of(problem)
        if not bytes or not is_open or adapter.phase() ~= "menu" then return end
        local samples, rest = adapter.format.decode(bytes, {track = of.track, class = of.class, laps = of.laps,
                                                            driver = entry.driver, time = entry.milliseconds})
        if not samples then
            restomod.log("the recording of run %d does not work: %s", entry.id, rest)
            message = texts.broken
            return
        end
        start(run_of_player(of), {id = entry.id, name = entry.name, driver = entry.driver, time = entry.milliseconds,
                                  samples = samples, lap_times = rest})
    end)
end

-- The ghost of the time trial that runs now, or nil.
function ghosts.current() return current end

-- Whether the last run is still there to submit.
function ghosts.has_run() return runs.unsent() ~= nil end

-- What the last answer of the server was, as a text for the player, or nil.
function ghosts.message() return message end

-- The same for the HUD of the track. It is only there for some seconds after the finish and after the answer.
function ghosts.news() return runs.news() end

local function set_name(name)
    saved.name, saved.has_default_name = text.clean(name, MAX_NAME), nil
    save()
end

-- The name that the player typed for the high scores of the game. It counts until they choose one for the ghosts.
function ghosts.suggest_name(name)
    if saved.name ~= "" and not saved.has_default_name or text.clean(name, MAX_NAME) == "" then return end
    set_name(name)
    runs.send_waiting()
end

function ghosts.submit() runs.submit() end
function ghosts.started() runs.started() end

function ghosts.finished(run, samples)
    local ok, recording = xpcall(function() return adapter.format.encode(run, samples) end, debug.traceback)
    if not ok then return restomod.log("error in the recording of a time trial: %s", recording) end
    restomod.log("time trial finished: track %d, class %d, %d laps, %.2f s, %d bytes", run.track, run.class, run.laps,
                run.time / 1000, #recording)
    runs.finished(run, recording)
end

-- The next leaderboard that the player opens is the one with their new run.
local function on_sent(run)
    local chosen = choice()
    chosen.track, chosen.class, chosen.laps = run.track, run.class, run.laps
    if is_open then refresh() end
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
        parts.input("name", texts.name, MAX_NAME, function() return saved.name end, set_name),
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
    rows[#rows + 1] = parts.choice("upload", texts.upload, 2, saved.auto and 1 or 2,
                                   saved.auto and texts.automatic or texts.by_hand, function(n)
        saved.auto = n == 1
        save()
    end)
    local run = runs.unsent()
    if run then
        rows[#rows + 1] = {id = "submit", label = texts.submit, press = ghosts.submit,
                           value = ("%s %s"):format(adapter.tracks[run.track], text.clock(run.time / 1000))}
    end
    rows[#rows + 1] = {id = "alone", label = texts.alone, press = function() start(run_of_player(board())) end}

    local shown = message or list.problem and text_of(list.problem) or not list.total and texts.loading
        or list.total == 0 and texts.empty or nil
    return {name = "ghosts", title = texts.title, back = texts.back, message = shown, rows = rows, list = list,
            key = (shown or "") .. "\n" .. parts.key_of(rows)}
end

local was_menu = false

local function on_frame()
    runs.watch()
    local is_menu = adapter.phase() == "menu"
    if is_menu then
        if not was_menu then
            current = nil
            if is_open then refresh() end
            runs.send_waiting()
        end
        adapter.menu(is_open and view() or nil)
    end
    was_menu = is_menu
end

-- Starts the mod of a game.
function ghosts.run(game_adapter)
    adapter = game_adapter
    texts = all_texts[adapter.language]
    saved = restomod.load("ghosts")
    saved.drivers = type(saved.drivers) == "table" and saved.drivers or {}
    saved.choices = type(saved.choices) == "table" and saved.choices or {}
    if type(saved.name) ~= "string" then
        local online = restomod.load("multiplayer").name
        saved.name = type(online) == "string" and online or ""
    end
    if saved.auto == nil then saved.auto = true end
    runs = make_runs({adapter = adapter, saved = saved, save = save, texts = texts, text_of = text_of, sent = on_sent,
                      say = function(said) message = said end})
    if not adapter.drivers[saved.drivers[adapter.id]] then saved.drivers[adapter.id] = 1 end
    local chosen = choice()
    if not adapter.tracks[chosen.track] then chosen.track = 1 end
    if not adapter.classes[chosen.class] then chosen.class = adapter.default_class end
    if adapter.laps[position_of(chosen.laps, adapter.laps)] ~= chosen.laps then chosen.laps = adapter.default_laps end

    server.choose(saved.server)
    restomod.menu.text("ghost_server", "Server for ghosts, as https://example.com", server.address(), function(value)
        if not value:find("^https?://[^/]+") then error("the server has to look like https://example.com", 0) end
        saved.server = value
        server.choose(value)
        save()
        if is_open then refresh() end
    end)
    restomod.on_frame(on_frame)
end

return ghosts

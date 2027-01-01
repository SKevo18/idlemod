-- The last run of the player and its way to the leaderboard. It goes there by itself, or with a button if the player
-- has turned that off. Many games ask for a name after a good time. So the run of a player without a name waits for
-- that, and goes out under a default name when the menu is back.

local default_name = require "online.default_name"
local server = require "online.ghosts.server"
local settings = require "restomod.settings"
local unfair = require "online.unfair"

local NEWS_TIME = 8 -- seconds that the track shows what happened to a run

-- The owner has adapter, saved (with name, has_default_name and auto), save(), texts, text_of(problem), say(message)
-- for the screen, and sent(run), which runs when the server has a run.
return function(owner)
    local runs = {}
    local adapter, saved, texts = owner.adapter, owner.saved, owner.texts
    local last -- {run, recording, waits}, until the server has it
    local is_sending = false
    local news, news_end = nil, 0
    local started, has_cheat -- when the time trial started, or nil, and whether a cheat had an effect since then

    local function tell(message)
        owner.say(message)
        news, news_end = message, restomod.time() + NEWS_TIME
    end

    function runs.news() return restomod.time() < news_end and news or nil end

    -- The last run if the player can submit it now, or nil.
    function runs.unsent() return not is_sending and last and last.run or nil end

    local function send(sent)
        local run = sent.run
        is_sending = true
        tell(texts.sending)
        local values = {game = adapter.id, track = run.track, class = run.class, laps = run.laps, driver = run.driver,
                        time = run.time, name = saved.name, setup = #settings.setup}
        server.post("/api/runs", values, settings.setup .. sent.recording, function(answer, problem)
            is_sending = false
            tell(answer and texts.sent:format(tonumber(answer.rank) or 0) or owner.text_of(problem))
            if answer then
                if last == sent then last = nil end
                owner.sent(run)
            else
                sent.waits = saved.auto and problem == "lost"
            end
            if last ~= sent then runs.send_waiting() end
        end)
    end

    function runs.submit()
        if not last or is_sending then return end
        if saved.name == "" then return tell(texts.needs_name) end
        -- The server does not look into recordings, and one that does not work would stay on the leaderboard.
        local samples, reason = adapter.format.decode(last.recording, last.run)
        last.waits = false
        if samples then return send(last) end
        restomod.log("the last run cannot be submitted: %s", reason)
        last = nil
        tell(texts.broken)
    end

    -- Submits the last run if it is one that goes out by itself.
    function runs.send_waiting()
        if not last or not last.waits or is_sending then return end
        if saved.name == "" then
            saved.name, saved.has_default_name = default_name(), true
            owner.save()
        end
        runs.submit()
    end

    function runs.started() started, has_cheat = restomod.time(), false end

    -- Runs once for each picture.
    function runs.watch()
        if started and not has_cheat then has_cheat = restomod.menu.has_effect(started) end
    end

    function runs.finished(run, recording)
        runs.send_waiting()
        local problem = unfair(started and has_cheat, texts)
        started, last = nil, nil
        owner.say(nil)
        if problem then return tell(problem) end
        last = {run = run, recording = recording, waits = saved.auto}
        if saved.name ~= "" then runs.send_waiting() end
    end

    return runs
end

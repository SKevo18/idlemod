-- Says what the screens and the HUD of online races contain. It draws nothing, because each game shows them with its own
-- menus and fonts. The head of multiplayer.lua describes the results.

local parts = require "view"
local clock, input = parts.clock, parts.input

local MAX_NAME, CODE_LENGTH = 16, 5

-- Gives the functions that need everything that mp, the public part of multiplayer.lua, knows.
return function(mp, adapter, texts)
    local session, screens = mp.session, {}
    local code, own_vote, code_error = "", nil, nil

    local function track_name(track) return (adapter.tracks or mp.game().tracks)[track] end

    local function driver_row()
        return {id = "driver", label = texts.driver, value = adapter.drivers[mp.driver()], driver = mp.driver(),
                change = function(by) mp.set_driver(mp.driver() + by) end}
    end

    local function set_name(value) mp.set_name(parts.clean(value, MAX_NAME)) end

    local function set_code(value)
        code, code_error = value:gsub("%W", ""):sub(1, CODE_LENGTH):upper(), nil
    end

    local function home()
        local message = code_error or session.error or mp.connection() == "connecting" and texts.connecting or nil
        return {name = "home", title = texts.title, back = texts.back, message = message, rows = {
            input("name", texts.name, MAX_NAME, mp.name, set_name),
            driver_row(),
            {id = "quick", label = texts.quick_play, press = mp.quick_play},
            {id = "create", label = texts.create, press = mp.create_room},
            input("code", texts.code, CODE_LENGTH, function() return code end, set_code),
            {id = "join", label = texts.join, press = function()
                if #code == CODE_LENGTH then mp.join_room(code) else code_error = texts.code_length end
            end},
        }}
    end

    -- One of the settings of a private room, which only its owner can change.
    local function setting(id, label, count, name_of)
        local settings = session.lobby.settings
        local row = {id = id, label = label, value = name_of(settings[id])}
        if mp.is_owner() then
            row.change = function(by)
                if id == "pick" then settings.pick = settings.pick == "vote" and "random" or "vote"
                else settings[id] = (settings[id] - 1 + by) % count + 1 end
                mp.configure(settings)
            end
        end
        return row
    end

    local function headline(lobby)
        if lobby.phase == "waiting" then
            if lobby.code == "" then return texts.waiting_players end
            return mp.is_owner() and texts.ready_owner or texts.waiting_owner
        end
        local seconds = math.ceil(mp.remaining() or 0)
        if lobby.phase == "voting" then
            if lobby.next > 0 then return texts.next:format(track_name(lobby.next), seconds) end
            return texts.choose:format(seconds)
        end
        return lobby.phase == "results" and texts.results or texts.racing
    end

    local function room(lobby)
        local rows, game = {}, mp.game()
        if lobby.code ~= "" then
            rows[1] = setting("pick", texts.next_track, 2, function(pick) return texts[pick] end)
            if #game.laps > 1 then
                rows[#rows + 1] = setting("laps", texts.laps, #game.laps, function(n) return tostring(game.laps[n]) end)
            end
            if #game.classes > 1 then
                rows[#rows + 1] = setting("class", texts.class, #game.classes, function(n) return game.classes[n] end)
            end
        end
        rows[#rows + 1] = driver_row()
        if lobby.code ~= "" and mp.is_owner() and lobby.phase == "waiting" then
            rows[#rows + 1] = {id = "start", label = texts.start, press = mp.start_race}
        end
        return rows
    end

    local function vote(lobby)
        local rows = {}
        for track, count in ipairs(lobby.votes) do
            rows[track] = {id = "track" .. track, label = track_name(track), track = track, is_marked = own_vote == track,
                           value = count > 0 and texts.votes:format(count) or nil,
                           press = function()
                               own_vote = track
                               mp.vote(track)
                           end}
        end
        return rows
    end

    local function lobby_screen(lobby)
        local is_vote = lobby.phase == "voting" and lobby.next == 0
        if not is_vote then own_vote = nil end
        local view = {name = is_vote and "vote" or "room", title = headline(lobby), message = session.error, back = texts.leave,
                      subtitle = lobby.code ~= "" and texts.room:format(lobby.code) or texts.public,
                      rows = is_vote and vote(lobby) or room(lobby), players = {}, results = {}}
        for i, player in ipairs(lobby.players) do
            local detail = player.racing and texts.is_racing or player.wins > 0 and texts.wins:format(player.wins) or ""
            view.players[i] = {name = player.name, detail = detail, driver = player.driver, is_own = player.id == mp.own_id()}
        end
        for i, result in ipairs(lobby.results) do view.results[i] = {name = result.name, time = clock(result.time)} end
        return view
    end

    local function leave()
        return {name = "leave", title = texts.title, back = texts.go_on, rows = {
            {id = "leave_race", label = texts.leave_race, press = mp.quit_race},
        }}
    end

    -- Everything that can be seen, as one text.
    local function key_of(view)
        local seen = {view.name, view.title, view.subtitle or "", view.message or "", parts.key_of_rows(view.rows)}
        for _, player in ipairs(view.players or {}) do
            seen[#seen + 1] = player.name .. "\1" .. player.detail .. "\1" .. player.driver
        end
        for _, result in ipairs(view.results or {}) do seen[#seen + 1] = result.name .. "\1" .. result.time end
        return table.concat(seen, "\n")
    end

    function screens.view(is_race)
        local view = is_race and leave() or session.lobby and lobby_screen(session.lobby) or home()
        view.key = key_of(view)
        return view
    end

    local function standings(race)
        local list = {}
        for i, slot in ipairs(race.slots) do
            list[i] = {slot = i, name = slot.name, is_own = slot.is_local, left = slot.left, time = slot.time,
                       progress = race:progress(i)}
        end
        table.sort(list, function(a, b)
            if a.time ~= b.time then return (a.time or math.huge) < (b.time or math.huge) end
            if a.left ~= b.left then return b.left end
            if a.progress ~= b.progress then return a.progress > b.progress end
            return a.slot < b.slot
        end)
        for place, entry in ipairs(list) do
            entry.place, entry.detail = place, entry.time and clock(entry.time) or entry.left and texts.has_left or ""
        end
        return list
    end

    function screens.hud(race)
        local hud = {nametags = {}, messages = {}}
        for slot, info in ipairs(race.slots) do
            if not info.is_local and not info.left and race:state(slot) then
                local x, y, distance = adapter.nametag(race, slot)
                if x then
                    hud.nametags[#hud.nametags + 1] = {text = info.name, x = x, y = y, distance = distance, slot = slot}
                end
            end
        end
        table.sort(hud.nametags, function(a, b) return a.distance > b.distance end) -- the near ones are drawn last

        if race.phase == "ready" then hud.messages[1] = texts.wait_start end
        local seconds = session.lobby and session.lobby.phase == "racing" and mp.remaining()
        if seconds then hud.messages[#hud.messages + 1] = texts.ends:format(math.ceil(seconds)) end
        for _, notice in ipairs(session.notices) do
            if #hud.messages < 4 then hud.messages[#hud.messages + 1] = notice.text end
        end
        if race.phase == "finished" then hud.standings = standings(race) end
        return hud
    end

    return screens
end

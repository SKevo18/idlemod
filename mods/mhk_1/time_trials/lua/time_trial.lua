-- The track during a time trial. The game plays our ghost as its own phantom, and its own recording becomes the run of
-- the player.

local ffi = require "ffi"
local ghosts = require "online.ghosts"
local geometry = require "lib.geometry"
local elements = require "engines.kart.elements"
local frames = require "mod.frames"
local game = restomod.game
local call = game.functions

local DRIVERS = game.drivers
local LAPS = 3
local PLAYS = 32                -- mhk_ghost.state
local NAMETAG_HEIGHT = 14

local time_trial = {
    LAPS = LAPS,
    ghost = nil,                -- the one of the time trial that start() began, or nil
}

local function is_time_trial() return game.application().mode == 0 end

local function chosen(name) return game.text(call.get_variable(game.application(), name)) end

local function chosen_track() return tonumber(chosen("Track"):match("^track:(%d+)$")) end

local function chosen_driver()
    local driver = chosen("Player1:Character")
    for i, name in ipairs(DRIVERS) do
        if name:lower() == driver then return i end
    end
end

-- After a good time, the game asks for a name in a popup of the menu.
restomod.hook(game.symbols.functions.menu_command, function(original, game_menu, command)
    if game.text(command) == "savenameinput" and is_time_trial() then
        local name = game_menu.typed_name
        if name.text ~= nil then ghosts.suggest_name(elements.from_font(ffi.string(name.text, name.length))) end
    end
    original(game_menu, command)
end)

-- The game makes the karts of the others with this too. The phantom gets the model of our driver.
restomod.hook(game.symbols.functions.create_kart, function(original, track, driver, kind, ...)
    local ghost = time_trial.ghost
    if ghost and is_time_trial() and game.text(kind) == "phantom" then driver = game.to_name(DRIVERS[ghost.driver]) end
    return original(track, driver, kind, ...)
end)

local function on_finish(original, track, state)
    local application = game.application()
    local time = math.floor((application.time - track.race_time) * 1000) -- the game cuts off the rest too
    local driver, number, kart = chosen_driver(), chosen_track(), track.players[0]
    -- With PhantomMode=local, the game would replace the file of the player if the run is faster than our ghost.
    local mode = application.ghost_mode
    if time_trial.ghost and mode == 3 then application.ghost_mode = 4 end
    original(track, state)
    application.ghost_mode = mode
    local recorded = application.recording
    if recorded == nil or recorded.frames.first == nil or kart == nil then return end
    if not driver or not number or track.laps ~= LAPS then return end
    ghosts.finished({track = number, class = 1, laps = LAPS, driver = driver, time = time},
                    frames.read(recorded, kart.entity))
end

restomod.hook(game.symbols.functions.set_track_state, function(original, track, state)
    local ghost = time_trial.ghost
    if is_time_trial() then
        if state == 8 and track.state ~= 8 then return on_finish(original, track, state) end
        -- The lights before the start, also after a restart. After the pause menu (5) they only go on.
        if state == 3 and track.state ~= 5 then ghosts.started() end
        -- During the lights before the start everything is loaded, and the phantom does not play yet.
        if state == 3 and ghost and track.ghost ~= nil and track.ghost.state ~= PLAYS then
            frames.fill(track.ghost, ghost.samples)
        end
    end
    original(track, state)
end)

local position = ffi.new("mhk_position")
local function nametag(phantom)
    local view, projection = restomod.transforms()
    if not view then return end
    phantom.entity.class_address.get_position(phantom.entity, position)
    local x, y, distance = geometry.project(view, projection, position.x, position.height + NAMETAG_HEIGHT, position.y)
    return x and {text = time_trial.ghost.name, x = x, y = y, distance = distance}
end

restomod.hook(game.symbols.functions.update_track, function(original, track)
    original(track)
    -- It can be over and deleted.
    if game.track() ~= track or track.overlay == nil then return end
    elements.set_text(track.overlay, "ghnews", is_time_trial() and ghosts.news() or "")
    if not time_trial.ghost then return end
    local plays = track.ghost ~= nil and track.ghost.state == PLAYS
    elements.place_tag(track.overlay, "overlay:text:gh:tag", "ghtag", plays and nametag(track.ghost) or nil)
end)

return time_trial

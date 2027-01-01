-- Time trials against the ghosts of others, see runtime/lua/ghosts.lua. The game loads the phantom of the track that comes
-- with it. This gives it another driver and other frames, so the game plays it like its own ones. The game never gets
-- data that recording.decode did not check.
local folder = ...
local ffi = require "ffi"
local bit = require "bit"
local ghosts = require "online.ghosts"
local geometry = require "lib.geometry"
local recording = require "online.ghosts.recording"
local kart_menu = require "engines.kart.menu"
local game = idlemod.game
local call = game.functions
local menu = assert(loadfile(folder .. "\\menu.lua"))()

local DRIVERS, TRACKS = game.drivers, #game.track_names
local LAPS = 3
local PLAYS = 32                -- mhk_ghost.state
local STARTS_TRACK = 4          -- mhk_menu.orders
local NAMETAG_HEIGHT = 14

-- The motions of Animations.ini. Each model has them in another order, so a recording has positions in this list. The first
-- one is what a kart does that has no motion.
local MOTIONS = {"27", "01", "01f", "02", "02f", "03", "04", "05", "06", "07", "08", "09", "10", "11", "11b", "11c", "11f",
                 "11s", "13", "16", "22", "22b", "22f", "23", "24", "25", "28"}

-- The screens of the menu where a time trial can start. The others show the result of the last one, or belong to the
-- start of the game.
local SCREENS = {["screen:mainmenu"] = true, ["screen:gamemode"] = true, ["screen:character"] = true,
                 ["screen:track"] = true, ["screen:ghosts"] = true}

local format = recording.format(1, {
    {"x", "i32", 10, -20000, 20000}, {"y", "i32", 10, -20000, 20000}, {"height", "i16", 10, -3000, 3000},
    {"yaw", "i32", 10, -100000, 100000}, -- degrees, which go on counting after 360
    {"motion", "u8", 1, 1, #MOTIONS}, {"frame", "u16", 1, 0, 1000},
})

local adapter = {
    id = "mhk_1",
    language = "de",
    drivers = DRIVERS,
    tracks = game.track_names,
    classes = {"Normal"},
    laps = {LAPS},
    default_class = 1,
    default_laps = LAPS,
    format = format,
    menu = menu.show,
}
menu.drivers = adapter.drivers

local ghost                     -- the one of the time trial that start() began, or nil

local function is_time_trial() return game.application().mode == 0 end

local function chosen(name) return game.text(call.get_variable(game.application(), name)) end

local function chosen_track() return tonumber(chosen("Track"):match("^track:(%d+)$")) end

local function chosen_driver()
    local driver = chosen("Player1:Character")
    for i, name in ipairs(DRIVERS) do
        if name:lower() == driver then return i end
    end
end

-- The menu

function adapter.phase()
    local game_menu = game.menu()
    -- A track that starts again goes through the menu too, and the ghost has to stay then.
    if not game_menu or bit.band(game_menu.orders, STARTS_TRACK) ~= 0 or not SCREENS[kart_menu.current(game_menu)] then
        return "busy"
    end
    ghost = nil
    return "menu"
end

function menu.open()
    local name = kart_menu.get_text(game.menu().overlay, "menu:switch:track")
    local track = tonumber(name:match("track:(%d+)$"))
    ghosts.open(track and track <= TRACKS and track or nil)
end

function adapter.start(run, new_ghost)
    local application, game_menu = game.application(), game.menu()
    ghost = new_ghost
    menu.close()
    application.mode = 0
    call.set_variable(application, "Player1:Character", game.to_name(DRIVERS[run.driver]))
    call.set_variable(application, "Track", game.to_name("Track:" .. run.track))
    game_menu.orders = bit.bor(game_menu.orders, STARTS_TRACK)
end

-- Frames

-- The motions of the model of a kart: a list of {position in MOTIONS, frames} from 0 on, and the numbers by position.
-- The names have a prefix for the driver, such as "ALK_11b".
local function motions_of(entity)
    local motions = idlemod.follow("mhk_motions *", ffi.cast("uint8_t *", entity) + 0x54, 0, 0x40, 0xBC)
    if not motions or motions[0] == nil then return {}, {} end
    local list, numbers, positions = {}, {}, {}
    for position, name in ipairs(MOTIONS) do positions[name] = position end
    for number = 0, motions[0].count - 1 do
        local entry = motions[0].list[number]
        local name = ffi.string(entry.name, ffi.sizeof(entry.name)):match("^%a+_(%w+)")
        local position = name and positions[name:lower()]
        if position then
            list[number] = {position, math.max(entry.frames, 0)}
            numbers[position] = numbers[position] or number
        end
    end
    return list, numbers
end

-- Gives the phantom of the track the driving of our ghost.
local function fill(phantom)
    local list, numbers = motions_of(phantom.entity)
    if not numbers[1] then error("the model of the ghost has no motions") end
    local frames, frame = phantom.frames, ffi.new("mhk_ghost_frame", {{1}, {2}})
    frames.last = frames.first
    for _, sample in ipairs(ghost.samples) do
        local number = numbers[sample.motion] or numbers[1]
        frame.position.x, frame.position.y, frame.position.height = sample.x, sample.y, sample.height
        frame.rotation.yaw = sample.yaw
        frame.animation, frame.animation_frame = number, math.min(sample.frame, list[number][2])
        frame.time = sample.time / 1000
        call.insert_frame(frames, frames.last, frame)
    end
end

-- What the game has recorded.
local function read(recorded, entity)
    local list, samples = motions_of(entity), {}
    local first = recorded.frames.first
    for i = 0, tonumber(recorded.frames.last - first) - 1 do
        local frame = first[i]
        local entry = list[frame.animation] or {1, 0}
        local sample = {time = math.floor(frame.time * 1000 + 0.5), x = frame.position.x, y = frame.position.y,
                        height = frame.position.height, yaw = frame.rotation.yaw, motion = entry[1],
                        frame = math.max(0, math.min(frame.animation_frame, entry[2]))}
        -- The one at the finish can come right after the one before.
        local before = samples[#samples]
        samples[before and before.time >= sample.time and #samples or #samples + 1] = sample
    end
    return samples
end

-- The track

-- The game makes the karts of the others with this too. The phantom gets the model of our driver.
idlemod.hook(game.symbols.functions.create_kart, function(original, track, driver, kind, ...)
    if ghost and is_time_trial() and game.text(kind) == "phantom" then driver = game.to_name(DRIVERS[ghost.driver]) end
    return original(track, driver, kind, ...)
end)

local function on_finish(original, track, state)
    local application = game.application()
    local time = math.floor((application.time - track.race_time) * 1000) -- the game cuts off the rest too
    local driver, number, kart = chosen_driver(), chosen_track(), track.players[0]
    -- With PhantomMode=local, the game would replace the file of the player if the run is faster than our ghost.
    local mode = application.ghost_mode
    if ghost and mode == 3 then application.ghost_mode = 4 end
    original(track, state)
    application.ghost_mode = mode
    local recorded = application.recording
    if recorded == nil or recorded.frames.first == nil or kart == nil or not driver or not number or track.laps ~= LAPS then
        return
    end
    ghosts.finished({track = number, class = 1, laps = LAPS, driver = driver, time = time}, read(recorded, kart.entity))
end

idlemod.hook(game.symbols.functions.set_track_state, function(original, track, state)
    if is_time_trial() then
        if state == 8 and track.state ~= 8 then return on_finish(original, track, state) end
        -- The lights before the start: everything is loaded, and the phantom does not play yet.
        if state == 3 and ghost and track.ghost ~= nil and track.ghost.state ~= PLAYS then fill(track.ghost) end
    end
    original(track, state)
end)

local position = ffi.new("mhk_position")
local function nametag(phantom)
    local view, projection = idlemod.transforms()
    if not view then return end
    phantom.entity.class_address.get_position(phantom.entity, position)
    local x, y, distance = geometry.project(view, projection, position.x, position.height + NAMETAG_HEIGHT, position.y)
    return x and {text = ghost.name, x = x, y = y, distance = distance}
end

idlemod.hook(game.symbols.functions.update_track, function(original, track)
    original(track)
    if not ghost or game.track() ~= track or track.overlay == nil then return end -- it can be over and deleted
    local plays = track.ghost ~= nil and track.ghost.state == PLAYS
    kart_menu.place_tag(track.overlay, "overlay:text:gh:tag", "ghtag", plays and nametag(track.ghost) or nil)
end)

ghosts.run(adapter)

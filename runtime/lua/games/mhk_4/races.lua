-- Races of Moorhuhn Kart Thunder that a mod starts, with karts that somebody else drives or has driven. The game has a LAN
-- mode with karts that have no motor and no driver, and this uses them. Online races and ghosts share it.
--
-- A race is a table with these fields:
--
--   session       one of mhk4.sessions
--   track, class  positions in the lists below, starting at 1
--   laps          number of laps
--   karts         a list of {driver, name, is_player}. The driver is a position too, and the name can be nil.
--   place(kart, slot)     moves the kart of somebody else, once for each picture. The slot is its position in karts.
--   is_gone(slot)         whether a kart is not there any more
--   is_ranked(slot)       whether a kart counts for the ranks
--   is_solid              whether the other karts touch something
--   before_update(game_race), after_update(game_race)     around the work of the game for a picture, can be left out
--   on_delete()           can be left out, runs when the track is gone
--
-- races.start adds player, the number of the player's kart from 0 on, and picture, a count.

local ffi = require "ffi"
local geometry = require "lib.geometry"
local mhk4 = require "games.mhk_4"
local symbols = mhk4.symbols

local set_string = idlemod.func(symbols.set_string)
local remove_kart = idlemod.func(symbols.remove_kart)

-- The names in the config.xml of the game
local TRACKS = {"berlin", "sydney", "macao", "stpetersburg", "mexico", "peking", "miami", "vegas", "dubai"}
local KARTS = {"moorhuhn", "alien", "pumpkin", "ape", "hank", "kroet", "frog"}

local SOLID = 16

local races = {
    -- What the player reads, in the order of internal/multiplayer/games/mhk_4.json
    drivers = {"Moorhuhn", "Alien", "Pumpkin", "Affe", "Hank", "Kröt", "Frosch"},
    tracks = {"Berlin", "Sydney", "Macao", "St. Petersburg", "Mexico City", "Peking", "Miami", "Las Vegas", "Dubai"},
}

-- From races.start until the game is back in its menu
local current

local function text_of(string)
    return ffi.string(string.capacity < 16 and string.text or string.pointer, string.size)
end

local function assign(string, text) set_string(string, text, #text) end

-- The settings of the last race decide which page the menu opens and which values its pages show.
local function save(settings)
    local saved = {numbers = ffi.new("mhk4_settings", settings), track = text_of(settings.track), karts = {}, names = {}}
    for i = 0, 6 do saved.karts[i], saved.names[i] = text_of(settings.karts[i]), text_of(settings.names[i]) end
    return saved
end

local function restore(settings, saved)
    for _, field in ipairs {"session", "mode", "track_number", "engine_class", "laps", "drivers", "upgrades", "places",
                            "player"} do settings[field] = saved.numbers[field] end
    assign(settings.track, saved.track)
    for i = 0, 6 do
        assign(settings.karts[i], saved.karts[i])
        assign(settings.names[i], saved.names[i])
    end
end

-- Whether the game is in its menu and a race can start.
function races.is_menu()
    local program = mhk4.program()
    if not program or program.state ~= mhk4.states.menu then return false end
    if current and current.is_over then current = nil end
    return current == nil
end

-- The race of the game if it is this one, otherwise nil or false.
function races.running(race)
    return race ~= nil and race == current and not race.is_over and mhk4.race()
end

-- Only works while races.is_menu().
function races.start(race)
    local program = mhk4.program()
    local settings = program.settings
    race.saved, race.picture, race.puppets = save(settings), 0, {}

    settings.session, settings.mode = race.session, mhk4.modes.race
    settings.engine_class, settings.laps = race.class - 1, race.laps
    assign(settings.track, TRACKS[race.track])
    ffi.fill(settings.upgrades, ffi.sizeof(settings.upgrades))
    for i = 0, 6 do
        local kart = race.karts[i + 1]
        settings.drivers[i] = not kart and mhk4.drivers.none or kart.is_player and mhk4.drivers.player or mhk4.drivers.remote
        if kart then
            settings.places[i] = i
            assign(settings.karts[i], KARTS[kart.driver])
            assign(settings.names[i], kart.name or "")
            if kart.is_player then race.player = i else race.puppets[i + 1] = {} end
        end
    end
    settings.player = race.player
    program.state = mhk4.states.delete_menu
    current = race
end

local matrix = ffi.new("float[16]")
local get_matrix = ffi.typeof("float *(__thiscall *)(mhk4_node *, float *, double, int)")

-- Fills the place, the rotation and the speed of an mp_state from a kart.
function races.read(kart, state)
    local m = ffi.cast(get_matrix, kart.chassis.methods[4])(kart.chassis, matrix, 0, 1)
    state.x, state.y, state.z = m[12], m[13], m[14]
    state.qx, state.qy, state.qz, state.qw = geometry.to_quaternion(m[0], m[1], m[2], m[4], m[5], m[6], m[8], m[9], m[10])
    state.vx, state.vy, state.vz = kart.velocity[0], kart.velocity[1], kart.velocity[2]
end

-- Moves a kart of the LAN mode. The game turns the wheels and the driver for left and right itself.
function races.move(kart, state, is_left, is_right)
    kart.x, kart.y, kart.z = state.x, state.y, state.z
    local ax, ay, az, _, _, _, cx, cy, cz = geometry.to_matrix(state.qx, state.qy, state.qz, state.qw)
    kart.side[0], kart.side[1], kart.side[2] = -ax, -ay, -az
    kart.forward[0], kart.forward[1], kart.forward[2] = cx, cy, cz
    kart.velocity[0], kart.velocity[1], kart.velocity[2] = state.vx, state.vy, state.vz
    kart.item = mhk4.items.none
    kart.controls.left, kart.controls.right = is_left and 1 or 0, is_right and 1 or 0
end

-- Where the name of a kart is in the picture: x, y, distance, or nil if it is behind the camera.
function races.nametag(kart)
    local view, projection = idlemod.transforms()
    if view then return geometry.project(view, projection, kart.x, kart.y + 1.6, kart.z) end
end

local function make_ghostly(kart)
    local function let_through(object)
        if object.geom ~= nil then object.geom.flags = bit.band(object.geom.flags, bit.bnot(SOLID)) end
    end
    for i = 0, kart.model.children_end - kart.model.children - 1 do
        local child = kart.model.children[i]
        if child.kind == 5 then let_through(child) end
    end
    let_through(kart.shell)
end

-- create_kart takes the first figure of a driver in the scene, because no two karts of the game have the same driver.
-- These switches make it take the second one, the third one and so on.
local take_figure = {}
for i = 2, 7 do
    local push = ("6A %02X"):format(i)
    take_figure[i] = idlemod.patches{{0x49C852, "6A 01", push}, {0x49D5E4, "6A 01", push}}
end

idlemod.hook(symbols.create_kart, function(original, kart, renderer, scene, number, config, ...)
    local count = 1
    if current and not current.is_over then
        for i = 1, number do
            if current.karts[i].driver == current.karts[number + 1].driver then count = count + 1 end
        end
    end
    if count > 1 then take_figure[count](true) end
    local result = original(kart, renderer, scene, number, config, ...)
    if count > 1 then take_figure[count](false) end
    return result
end)

idlemod.hook(symbols.update_race, function(original, game_race, input)
    local race = races.running(current) and current
    if race then
        race.picture = race.picture + 1
        if race.before_update then race.before_update(game_race) end
    end
    original(game_race, input)
    if race and race.after_update then race.after_update(game_race) end
end)

idlemod.hook(symbols.update_remote_kart, function(original, kart, time, step)
    local slot = kart.number + 1
    local game_race = races.running(current)
    local puppet = game_race and current.puppets[slot]
    if puppet then
        if current.is_gone(slot) then
            if puppet.is_gone then return end
            puppet.is_gone = true
            kart.y = -500
            original(kart, time, step)
            if current.is_solid then remove_kart(kart, 0) else make_ghostly(kart) end
            mhk4.gui.show(game_race.hud.map_points[kart.number], false)
            return
        end
        puppet.is_gone = false
        -- All steps of the physics of one picture are at the same time.
        if puppet.picture ~= current.picture then
            puppet.picture = current.picture
            current.place(kart, slot)
        end
        kart.reset = 0
    end
    original(kart, time, step)
    if puppet and not current.is_solid then make_ghostly(kart) end
end)

-- The game sorts the karts by lap and place, and those that drive on after the finish must not swap their ranks.
idlemod.hook(symbols.update_ranks, function(original, game_race)
    if not races.running(current) then return original(game_race) end
    local laps, finished = {}, {}
    for i = 0, game_race.kart_count - 1 do
        local kart = game_race.karts[i]
        laps[i] = kart.lap
        if not current.is_ranked(i + 1) then
            kart.lap = -1000
        elseif kart.finished ~= 0 then
            finished[#finished + 1] = kart
        end
    end
    table.sort(finished, function(a, b) return a.finish_time < b.finish_time end)
    for i, kart in ipairs(finished) do kart.lap = 1000 - i end
    original(game_race)
    for i, lap in pairs(laps) do game_race.karts[i].lap = lap end
end)

idlemod.hook(symbols.move_map_point, function(original, hud, number, at)
    local puppet = races.running(current) and current.puppets[number + 1]
    if not (puppet and puppet.is_gone) then original(hud, number, at) end
end)

idlemod.hook(symbols.delete_race, function(original, game_race)
    original(game_race)
    if current then
        if current.on_delete then current.on_delete() end
        current.is_over = true
    end
end)

-- The program writes the result of a career race after delete_race, so it must not see the old settings before this.
idlemod.hook(symbols.create_main_page, function(original, game_menu)
    original(game_menu)
    if current and current.is_over then restore(mhk4.program().settings, current.saved) end
end)

return races

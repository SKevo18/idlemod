-- Races of Moorhuhn Kart 3 that a mod starts, with karts that somebody else drives or has driven. The game has such karts
-- only in its LAN mode, which needs a server of its own. So these are karts for the second keyboard in a normal race: they
-- get methods that say that nobody drives them here, and the controls of a LAN game. Online races and ghosts share it.
--
-- A race is a table with these fields:
--
--   mode          one of races.modes
--   track, class  positions in the lists below, starting at 1
--   laps          number of laps
--   karts         number of the kart from 0 on -> {driver, kart, place, name, puppet}. The driver is a position too, the kart
--                 is a model from 0 to 7, the place is the one on the grid from 0 on, and the name can be nil. The player
--                 drives number 0, because the game shows it on the minimap and follows it with the camera. The others
--                 have a puppet, a table that belongs to the mod.
--   can_restart   whether the button "Rennen neu starten" loads the same race again
--   on_load(game), on_unload(game)        can be left out
--
-- races.start adds game, the race of the game while it is there, and puppets, number -> puppet. A puppet gets home, the
-- place on the grid. races.follow moves it, and is_out = true takes it out of sight.

local ffi = require "ffi"
local geometry = require "lib.geometry"
local mhk3 = require "games.mhk_3"
local symbols = mhk3.symbols

local add_normal = idlemod.func(symbols.add_normal)

local races = {
    modes = {time_trial = 0, one_race = 1},
    WAITING = -1,                   -- start_state
    STEP = 0.01,                    -- seconds of a step of the physics
    KART_LENGTH = 2.5,
    -- Bits in the flags of an mp_state
    FINISHED = 1, REVERSING = 2, LEFT = 4, RIGHT = 8,
    -- What the player reads, in the order of internal/multiplayer/games/mhk_3.json, which is also the one of the game
    drivers = {"Moorhuhn", "Affe", "Alien", "Kröt", "Pumpkin", "Tod"},
    tracks = {"Steinzeit", "Ägypten", "Rom", "Robin Hood", "Pirateninsel", "Wilder Westen", "Shlimalaya", "Ufo"},
}
local STEP = races.STEP
local KEYBOARD, SECOND_KEYBOARD, NETWORK = 0, 1, 3
local MOST_KARTS = 6
local OUT = -1000                   -- where the game puts karts that are out of a race

-- The game makes six karts for every race and one for a time trial. In a race of a mod it reads the number from here.
local kart_count = ffi.new("int32_t[1]", MOST_KARTS)
local function hex_of(address)
    local value, bytes = tonumber(ffi.cast("uintptr_t", address)), {}
    for i = 1, 4 do bytes[i] = ("%02X"):format(math.floor(value / 256 ^ (i - 1)) % 256) end
    return table.concat(bytes, " ")
end
local set_kart_count = idlemod.patches {
    {0x4AB072, "8B 57 28 F7 DA 1B D2 83 E2 05 42", "8B 15 " .. hex_of(kart_count) .. " 0F 1F 44 00 00"},
}

-- Asks a kart for itself if it is driven at this computer. The game only looks for hits and contacts of such karts.
local OWN_KART = 1
local puppet_methods = ffi.new("void *[11]")
ffi.copy(puppet_methods, ffi.cast("void *", 0x545468), ffi.sizeof(puppet_methods))
puppet_methods[OWN_KART] = ffi.cast("void *", 0x437850) -- returns 0
local net_methods = ffi.cast("void **", 0x5412F4)

local menu    -- while the menu runs
local current -- from start() until the race is unloaded

-- What the settings were is all that a race changes. After this come the choices of the player in the menu.
local SAVED = ffi.offsetof("mhk3_settings", "_951")

-- The menu of the game if it can start a race now, otherwise nil.
function races.menu()
    if current or not menu or menu.page == nil or menu.page == menu.intro or menu.page == menu.lan then return end
    return menu
end

local leave_page = ffi.typeof("void (__thiscall *)(mhk3_page *)")

-- Only works while races.menu() gives one.
function races.start(race)
    local settings = menu.settings
    race.saved, race.puppets = ffi.string(settings, SAVED), {}
    settings.mode, settings.connection, settings.is_host = race.mode, 0, 1
    settings.track, settings.engine_class, settings.laps = race.track - 1, race.class - 1, race.laps
    local count = 0
    for number, kart in pairs(race.karts) do
        local player = settings.players[number]
        player.driver, player.kart, player.start_place = kart.driver - 1, kart.kart, kart.place
        if kart.name then
            ffi.fill(player.name, ffi.sizeof(player.name))
            ffi.copy(player.name, kart.name:sub(1, ffi.sizeof(player.name) - 1))
        end
        race.puppets[number] = kart.puppet
        count = count + 1
    end
    kart_count[0] = count
    set_kart_count(true)
    current = race
    ffi.cast(leave_page, menu.page.methods[3])(menu.page)
    menu.starts_race = 1
end

-- Ends the race in any phase and goes back to the menu.
function races.leave(race)
    race.is_over = true
    if race.game then race.game.is_over = 1 end
end

local function make_puppet(puppet, kart, settings)
    puppet.old_methods, puppet.old_controls = kart.methods, kart.controls
    puppet.controls = ffi.new("mhk3_net_controls", {methods = net_methods})
    kart.methods, kart.controls = puppet_methods, puppet.controls
    settings.controls[kart.number] = NETWORK
    local m, at = kart.matrix, kart.position
    puppet.home = {x = at.x, y = at.y, z = at.z, forward = {m[8], m[9], m[10]}}
    puppet.state, puppet.height, puppet.is_out = nil, nil, nil
end

idlemod.hook(symbols.run_menu, function(original, this)
    menu = this
    return original(this)
end)

idlemod.hook(symbols.load_race, function(original, game, sounds, device, settings)
    menu = nil
    if not current then return original(game, sounds, device, settings) end
    for number, kart in pairs(current.karts) do
        settings.controls[number] = kart.puppet and SECOND_KEYBOARD or KEYBOARD
    end
    local result = original(game, sounds, device, settings)
    current.game = game
    for number, puppet in pairs(current.puppets) do make_puppet(puppet, game.karts[number], settings) end
    if current.is_over then game.is_over = 1 end
    if current.on_load then current.on_load(game) end
    return result
end)

idlemod.hook(symbols.unload_race, function(original, game)
    if not current then return original(game) end
    local race, settings = current, game.settings
    if race.on_unload then race.on_unload(game) end
    for number, puppet in pairs(race.puppets) do
        local kart = game.karts[number]
        kart.methods, kart.controls = puppet.old_methods, puppet.old_controls
    end
    local starts_again = race.can_restart and settings.is_next ~= 0
    local result = original(game)
    race.game = nil
    if starts_again then return result end -- the game loads the race again now, without its menu
    ffi.copy(settings, race.saved, SAVED)
    set_kart_count(false)
    current = nil
    return result
end)

local vector = ffi.new("mhk3_vector")
function races.vector_of(x, y, z)
    vector.x, vector.y, vector.z = x, y, z
    return vector
end
local vector_of = races.vector_of

-- Methods without arguments of the controls
local get_control = ffi.typeof("int (__thiscall *)(void *)")
local function control(kart, index)
    return ffi.cast(get_control, ffi.cast("void ***", kart.controls)[0][index])(kart.controls)
end

local function speed_of(kart)
    if kart.pressed_time ~= 0 or kart.crushed_time ~= 0 or kart.fall_time ~= 0 then return 0, 0, 0 end
    local at, before = kart.position, kart.before
    return (at.x - before.x) / STEP, (at.y - before.y) / STEP, (at.z - before.z) / STEP
end

-- Fills the place, rotation, speed and flags of an mp_state from a kart, and returns the height of the ground below it.
function races.read(kart, state, game)
    local m = kart.matrix
    local has_moved = game.time > 0 -- before the first step, some fields hold what was in the memory before
    local size = math.sqrt(m[0] ^ 2 + m[1] ^ 2 + m[2] ^ 2)
    if size == 0 then size = 1 end
    state.x, state.y, state.z = kart.position.x, kart.position.y, kart.position.z
    state.qx, state.qy, state.qz, state.qw = geometry.to_quaternion(
        m[0] / size, m[1] / size, m[2] / size, m[4] / size, m[5] / size, m[6] / size,
        m[8] / size, m[9] / size, m[10] / size)
    if has_moved then state.vx, state.vy, state.vz = speed_of(kart) end
    state.flags = (kart.finished ~= 0 and races.FINISHED or 0) + (kart.is_reversing ~= 0 and races.REVERSING or 0)
        + (control(kart, 0) ~= 0 and races.LEFT or 0) + (control(kart, 1) ~= 0 and races.RIGHT or 0)
    return has_moved and kart.shadow or kart.position.y
end

-- Where a puppet has to be from the next step on. The height of the ground can be nil.
function races.follow(puppet, state, height)
    puppet.state, puppet.height = state, height
    puppet.controls.right = bit.band(state.flags, races.RIGHT) ~= 0 and 1 or 0
    puppet.controls.left = bit.band(state.flags, races.LEFT) ~= 0 and 1 or 0
end

-- An object keeps its place in the world until this method works it out again.
local update_place = ffi.typeof("void (__thiscall *)(mhk3_object *)")
local function refresh(object) ffi.cast(update_place, object.methods[10])(object) end

-- The game moves a kart by its speed, and then it looks how high the ground is. This puts the kart one step back, and
-- gives it a speed and a ground that lead to the right place.
local function prepare(puppet, kart)
    local state, x, y, z = puppet.state, nil, nil, nil
    local fx, fz, speed, shadow = 0, 1, 0, nil
    if puppet.is_out then
        x, y, z = OUT, 0, OUT
    elseif state then
        x, y, z = state.x, state.y, state.z
        local _, _, _, ux, uy, uz, forward_x, _, forward_z = geometry.to_matrix(state.qx, state.qy, state.qz, state.qw)
        fx, fz = forward_x, forward_z
        speed = math.min(math.sqrt(state.vx ^ 2 + state.vz ^ 2) * STEP, kart.top_speed)
        shadow = puppet.height
        for wheel = 0, 3 do add_normal(kart.normals[wheel], vector_of(ux, uy, uz)) end
    else
        local home = puppet.home
        x, y, z, fx, fz = home.x, home.y, home.z, home.forward[1], home.forward[3]
    end
    local length = math.sqrt(fx * fx + fz * fz)
    if length < 0.01 then fx, fz, length = 0, 1, 1 end
    fx, fz = fx / length, fz / length

    local is_reversing = state and bit.band(state.flags, races.REVERSING) ~= 0
    local way = is_reversing and -speed or speed
    local place = kart.body.matrix
    place[12], place[13], place[14] = x - fx * way, y, z - fz * way
    refresh(kart.body)
    kart.direction = vector_of(fx, 0, fz)
    kart.is_reversing = is_reversing and 1 or 0
    local slower = kart.finished ~= 0 and kart.parameters.braking or kart.parameters.rolling
    kart.speed = math.max(speed - slower, 0)
    kart.slide = vector_of(0, 0, 0)
    kart.fall_speed = 0
    for wheel = 0, 3 do kart.ground[wheel] = y end
    kart.shadow = shadow or y
    kart.wall_depth, kart.push_depth, kart.wind, kart.belt = 0, 0, nil, nil
end

idlemod.hook(symbols.move_kart, function(original, kart, time, seconds)
    local puppet = current and current.game and current.puppets[kart.number]
    if puppet then prepare(puppet, kart) end
    original(kart, time, seconds)
end)

-- Drivers of the same kind share one light, which no race of the game has. The last kart decides, so the one of the player
-- gets its light again at the end. A kart out of sight is at a dark place, and it takes the light of the player.
idlemod.hook(symbols.light_karts, function(original, game)
    if not current or current.game ~= game then return original(game) end
    local player, places = game.karts[0].position, {}
    for number, puppet in pairs(current.puppets) do
        local at = game.karts[number].position
        if puppet.is_out then
            places[at] = {at.x, at.z}
            at.x, at.z = player.x, player.z
        end
    end
    original(game)
    for at, place in pairs(places) do at.x, at.z = place[1], place[2] end
    local count = game.kart_count
    game.kart_count = 1
    original(game)
    game.kart_count = count
end)

-- Where the name of a kart at a place is in the picture: x, y, distance, or nil if it is behind the camera.
function races.nametag(at)
    local view, projection = idlemod.transforms()
    if view then return geometry.project(view, projection, at.x, at.y + 1.5, at.z) end
end

return races

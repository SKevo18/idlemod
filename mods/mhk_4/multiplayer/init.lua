-- Online races for Moorhuhn Kart Thunder, with the karts of the game's LAN mode (runtime/lua/games/mhk_4/races.lua). Its
-- network is never connected: positions, items and finish times come from the shared code instead of its messages.

local ffi = require "ffi"
local mp = require "online.multiplayer"
local races = require "games.mhk_4.races"
local menu = assert(loadfile(... .. "\\menu.lua"))()
local mhk4 = idlemod.game
local symbols, items = mhk4.symbols, mhk4.items

-- What the owner of a kart adds to an mp_state
ffi.cdef [[
typedef struct {
    uint32_t animations;        // one bit for each that runs
    uint32_t finish_time;       // in ms, because a float from the network can be a NaN that breaks LuaJIT
    int8_t lap;                 // as the game counts it, 0 before the start line
    uint8_t checkpoint;
} mhk4_extra;
]]
local FINISHED, RAMS, LEFT, RIGHT = 1, 2, 4, 8

-- Animations that a puppet copies, with their speed and the time to fade. The game itself starts the others on every
-- kart: steering, overtaking and the ones after the finish.
local ANIMATIONS = {
    [0] = {1, 0.1}, [3] = {1, 0.1}, [4] = {1, 0.1}, [5] = {1, 0.1}, [6] = {1, 0.1}, [13] = {1, 0}, [14] = {1, 0},
    [18] = {1, 0}, [19] = {1, 0.33}, [20] = {1, 0.2}, [21] = {1, 0}, [22] = {1, 0}, [23] = {1, 0}, [24] = {1, 0},
    [25] = {1, 0}, [26] = {1, 0}, [27] = {1, 0}, [28] = {0.5, 0}, [29] = {1, 0},
}
-- Items that become a thing on the track. The value is true if they belong to one driver.
local PROJECTILES = {
    [items.oil] = false, [items.rocket] = false, [items.fake_box] = false, [items.freeze] = false,
    [items.bananas] = true, [items.pumpkin] = true, [items.mole_hole] = true,
}
local PROJECTILE_SURFACE = 30
local NO_SOUND = 0xFFFF
-- Until the first steps of the physics some values of a kart are not set.
local FIRST_PICTURES = 10
-- How close a kart must be for the electric ray and the turtle shell of another one, as in the game.
local RAY_RANGE, RAM_RANGE = 9, 2.5

local hit_kart = idlemod.func(symbols.hit_kart)
local play_animation = idlemod.func(symbols.play_animation)
local stop_animation = idlemod.func(symbols.stop_animation)
local track_position = idlemod.func(symbols.track_position)
local set_start_text = idlemod.func(symbols.set_start_text)
local add_projectile = idlemod.func(symbols.add_projectile)

-- The LAN mode leaves a race without a connection, and this is where the game looks for one.
local connected = ffi.cast("uint8_t *", 0x554330 + 0x14)

-- 0 while the game waits for its window
local is_awake = ffi.cast("uint8_t *", 0x552124)

-- The race for races.start, until the game is back in its menu
local session

local position = ffi.new("float[3]")

-- Laps and the part of the lap, as the game compares them for the ranks
local function progress_of(game_race, kart)
    position[0], position[1], position[2] = kart.x, kart.y, kart.z
    return kart.lap + track_position(game_race.track_map, position) / 256
end

local function distance(a, b)
    return math.sqrt((a.x - b.x) ^ 2 + (a.y - b.y) ^ 2 + (a.z - b.z) ^ 2)
end

-- The race of the game if it is one of ours
local function our_race() return races.running(session) end

local function puppet_slot(kart)
    if our_race() and kart.number ~= session.player then return kart.number + 1 end
end

local adapter = {
    id = "mhk_4",
    kart_length = 2,
    language = "de",
    drivers = races.drivers,
    tracks = races.tracks,
    menu = menu.show,
}

function adapter.phase()
    if races.is_menu() then
        session = nil
        return "menu"
    end
    if not session or session.is_over then return "busy" end
    if not mhk4.race() or session.picture < FIRST_PICTURES then return "loading" end
    if not session.released then return "ready" end
    return mhk4.player().finished ~= 0 and "finished" or "racing"
end

function adapter.go() session.released = true end

-- With the pause menu the player leaves before the shared code knows it.
function adapter.leave()
    if session then session.leaving = true end
end

function adapter.time() return mhk4.player().finish_time end

function adapter.read(_, state)
    local game_race, kart = mhk4.race(), mhk4.player()
    races.read(kart, state)
    state.progress = progress_of(game_race, kart)
    state.lap, state.item = math.max(kart.lap - 1, 0), kart.item

    local controls = kart.controls
    state.flags = (kart.finished ~= 0 and FINISHED or 0) + (kart.ram_ticks > 0 and RAMS or 0)
                  + (controls.left ~= 0 and LEFT or 0) + (controls.right ~= 0 and RIGHT or 0)
    local extra = ffi.cast("mhk4_extra *", state.extra)
    for i in pairs(ANIMATIONS) do
        if kart.animations[i].active ~= 0 then extra.animations = extra.animations + 2 ^ i end
    end
    extra.finish_time, extra.lap, extra.checkpoint = kart.finish_time * 1000, kart.lap, kart.checkpoint
end

function adapter.receive(race, slot, kind, values)
    local game_race = our_race()
    local puppet = game_race and session.puppets[slot]
    if not puppet or race.slots[slot].left then return end
    local kart, player = game_race.karts[slot - 1], mhk4.player()

    if kind == "ray" then
        if kart.special_item == items.electric_ray and distance(kart, player) < RAY_RANGE then
            hit_kart(player, items.electric_ray, slot - 1, 0, 1)
        end
    elseif kind == "shot" then
        local is_special = PROJECTILES[values.item]
        if is_special == nil or is_special and values.item ~= kart.special_item then return end
        local at, direction = ffi.new("float[3]"), ffi.new("float[3]")
        for i, key in ipairs {"x", "y", "z"} do
            local part = values["d" .. key]
            if type(values[key]) ~= "number" or type(part) ~= "number" then return end
            at[i - 1], direction[i - 1] = values[key], part
        end
        local length = math.sqrt(direction[0] ^ 2 + direction[1] ^ 2 + direction[2] ^ 2)
        -- Each of them is a thing for the physics, so nobody may fill the track with them.
        local is_near = (at[0] - kart.x) ^ 2 + (at[1] - kart.y) ^ 2 + (at[2] - kart.z) ^ 2 < 30 ^ 2
        if not is_near or not (length > 0.5 and length < 1.5) or puppet.shots >= 20 then return end
        puppet.shots = puppet.shots + 1
        add_projectile(game_race.projectiles, values.item, at, direction, slot - 1)
    end
end

function adapter.nametag(_, slot) return races.nametag(mhk4.race().karts[slot - 1]) end

local function copy_animations(kart, puppet, wanted)
    for i, how in pairs(ANIMATIONS) do
        local mask = 2 ^ i
        local is_wanted, was_wanted = bit.band(wanted, mask) ~= 0, bit.band(puppet.animations, mask) ~= 0
        if is_wanted ~= was_wanted and kart.animation_data[i] ~= nil then
            if is_wanted then
                play_animation(kart, i, how[1], how[2], how[2], 10000, 1, 0, 0)
            else
                stop_animation(kart, i, -1, 0)
            end
        end
    end
    puppet.animations = wanted
end

local function place(kart, slot)
    local puppet, state = session.puppets[slot], session.race:state(slot)
    if state == nil then
        -- The LAN mode forgets the direction of the grid.
        ffi.copy(kart.forward, mhk4.player().forward, ffi.sizeof(kart.forward))
        ffi.copy(kart.side, mhk4.player().side, ffi.sizeof(kart.side))
        return
    end
    local flags = state.flags
    races.move(kart, state, bit.band(flags, LEFT) ~= 0, bit.band(flags, RIGHT) ~= 0)
    local extra = ffi.cast("const mhk4_extra *", state.extra)
    copy_animations(kart, puppet, extra.animations)

    -- Puppets drive through the checkpoints themselves. The lap of the owner is a bit ahead of the place where the
    -- puppet is, so it only counts when the two do not agree for a while.
    local clock = mhk4.race().time
    if kart.lap == extra.lap then
        puppet.lap_agreed = clock
    elseif clock - (puppet.lap_agreed or clock) > 1 then
        kart.lap, kart.checkpoint = extra.lap, extra.checkpoint % 3
    end
    puppet.lap_agreed = puppet.lap_agreed or clock

    puppet.finish_time = bit.band(flags, FINISHED) ~= 0 and extra.finish_time / 1000 or nil

    local player = mhk4.player()
    if bit.band(flags, RAMS) ~= 0 and kart.special_item == items.turtle_shell and distance(kart, player) < RAM_RANGE then
        hit_kart(player, items.turtle_shell, slot - 1, 0, 1)
    end
end

local function before_update(game_race)
    connected[0] = 1
    -- The countdown starts when all karts are ready, and the player can only make his own ready.
    ffi.fill(game_race.ready, game_race.kart_count, session.released and 1 or 0)
    if session.picture == 1 then set_start_text(game_race.hud, 1, 0) end
    if session.leaving then game_race.result = 1 end
    for _, puppet in pairs(session.puppets) do puppet.shots = math.max(puppet.shots - 0.2, 0) end
end

function adapter.start(race)
    local karts = {}
    for i, slot in ipairs(race.slots) do karts[i] = {driver = slot.driver, is_player = slot.is_local} end
    session = {
        race = race, session = mhk4.sessions.lan, track = race.track, class = race.class, laps = race.laps, karts = karts,
        place = place, before_update = before_update, on_delete = menu.delete_hud, is_solid = true,
        is_gone = function(slot) return race.slots[slot].left end,
        is_ranked = function(slot) return not race.slots[slot].left end,
    }
    races.start(session)
    for _, puppet in pairs(session.puppets) do puppet.animations, puppet.shots = 0, 0 end
end

-- The owner of a kart knows when it is through the finish line.
idlemod.hook(symbols.check_finish, function(original, kart, time, laps)
    local slot = puppet_slot(kart)
    if not slot then return original(kart, time, laps) end
    local finish_time = session.puppets[slot].finish_time
    if not finish_time then return 0 end
    if kart.finished == 0 then
        kart.lap = laps + 1
        original(kart, time, laps)
        kart.finish_time = finish_time
    end
    return 1
end)

-- The shared code shows the results, and a race with others is no record.
idlemod.hook(symbols.show_results, function(original, game_race)
    return our_race() and 0 or original(game_race)
end)

idlemod.hook(symbols.use_item, function(original, kart)
    if our_race() and kart.number == session.player and kart.item == items.electric_ray and kart.finished == 0 then
        session.race:send("ray", {})
    end
    original(kart)
end)

idlemod.hook(symbols.draw_projectiles, function(original, list, time, step, camera)
    original(list, time, step, camera)
    local game_race = our_race()
    if not game_race then return end
    menu.draw_hud(not session.released)
    -- The game waits for the others after the finish. The standings are there and say more.
    if mhk4.player().finished ~= 0 then mhk4.gui.show(game_race.hud.start_window, false) end
end)

-- The race of the others goes on without the window.
idlemod.hook(symbols.window_procedure, function(original, window, message, w, l)
    local result = original(window, message, w, l)
    if our_race() then is_awake[0] = 1 end
    return result
end)

-- A crash of the own game would also end the race for the others.
idlemod.hook(symbols.play_sound, function(original, program, sound)
    if our_race() and sound == NO_SOUND then return nil end
    return original(program, sound)
end)

idlemod.hook(symbols.add_projectile, function(original, list, item, at, direction, owner)
    original(list, item, at, direction, owner)
    if our_race() and owner == session.player then
        session.race:send("shot", {item = item, x = at[0], y = at[1], z = at[2],
                                   dx = direction[0], dy = direction[1], dz = direction[2]})
    end
end)

-- In the LAN mode the computer of the attacker decides what was hit. Here each player decides it for the own kart.
idlemod.hook(symbols.touch_projectile, function(original, settings, joint, contact)
    if our_race() then
        local is_first = contact.a.object.surface == PROJECTILE_SURFACE
        local geom, other = is_first and contact.a or contact.b, is_first and contact.b or contact.a
        local projectile, kart = geom.object.projectile, other.object.kart
        local is_solid = bit.band(geom.flags, 16) ~= 0
        if is_solid and kart.number == session.player and projectile.owner ~= session.player then
            hit_kart(kart, projectile.item, projectile.owner, 0, 1)
        end
    end
    return original(settings, joint, contact)
end)

mp.run(adapter)

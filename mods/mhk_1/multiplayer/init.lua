local folder = ...
local ffi = require "ffi"
local bit = require "bit"
local geometry = require "lib.geometry"
local game = idlemod.game
local call = game.functions
local pick_up = ffi.cast(game.symbols.pick_up[2], game.symbols.pick_up[1])
local menu = assert(loadfile(folder .. "\\menu.lua"))()

-- The part of a state that only this game knows.
ffi.cdef [[
typedef struct {
    int16_t chunk, laps, lap_offset;
    uint8_t animation, kart_state;
    float speed, turn;
} mhk_1_state;
]]

local DRIVERS, TRACKS = game.drivers, #game.track_names

-- The two places at the front are 1 and 6. The game has no places after 5, the rest is behind the last rows.
local GRID = {1, 6, 2, 3, 4, 5}
local ROW = 60 -- the smallest distance to the row in front, for karts 7 and 8

-- Sections of PowerUp.ini that traps and shots put on a kart. The first four lie on the road before.
local EFFECTS = {"effect:kaugummi", "effect:wurfloch", "effect:nagelbrett", "effect:wasserbombe",
                 "effect:feuerkugel", "effect:rakete-explode"}
local TRAPS = 4

-- Animations.ini. Loops start again when they stop. The frame of a steering animation comes from the steering wheel.
local ANIMATIONS = {
    {"Stand", loop = true}, {"Drive", loop = true}, {"PowerStart:Start"}, {"PowerStart:Fail", loop = true}, {"Brake"},
    {"Left", steers = true}, {"Right", steers = true}, {"SlideLeft", steers = true}, {"SlideRight", steers = true},
    {"TiltLeft", steers = true}, {"TiltRight", steers = true}, {"BackwardLeft", steers = true},
    {"BackwardRight", steers = true}, {"ExtraspeedDrive"}, {"ExtraspeedLeft", steers = true},
    {"ExtraspeedRight", steers = true}, {"TurnBack"}, {"DriveBack", loop = true}, {"Crash"}, {"Collide"},
    {"BackwardCollide"}, {"QuakeDrive", loop = true}, {"Skid", loop = true}, {"Gum"}, {"ShortDrop"}, {"Drop"},
    {"Respawn"},
}

local function indexed(list, key)
    local result = {}
    for i, entry in ipairs(list) do result[key and entry[key]:lower() or entry] = i end
    return result
end
local effect_numbers, item_numbers, animation_numbers = indexed(EFFECTS), indexed(game.items), indexed(ANIMATIONS, 1)

local QUIT = "menu:" .. menu.SCREEN
local COUNTDOWN = 4
local NAMETAG_HEIGHT = 14
local TRAP_RADIUS = 90          -- a trap that hit somebody is not further away
local REPEATED_HIT = 3          -- seconds in which news of a hit means the one that this game already shows

local race                      -- what start() got, or nil without an online race
local puppets                   -- by address of the kart, and by slot
local going, released, leaving, track_seen, track_prepared, finish_time
local before_race               -- settings of the game that a race changes
local last_place, velocity = nil, {x = 0, y = 0}
local granting = false          -- this script gives something to a puppet, and not the simulation
local picking_up = false

local place, rotation = ffi.new("mhk_position"), ffi.new("mhk_rotation")
local new_place, new_rotation = ffi.new("mhk_position", {1}), ffi.new("mhk_rotation", {2})

local function address(pointer) return tonumber(ffi.cast("uintptr_t", pointer)) end

local function place_of(object)
    object.entity.class_address.get_position(object.entity, place)
    return place.x, place.y, place.height
end

local function yaw_of(object)
    object.entity.class_address.get_yaw(object.entity, rotation)
    return rotation.yaw
end

local function clamp(value, low, high) return math.max(low, math.min(high, value)) end

-- A float from the network. LuaJIT crashes when it reads some NaN values, so this looks at the bits first.
local function finite(pointer)
    local bits = ffi.cast("const uint32_t *", pointer)[0]
    if bit.band(bits, 0x7F800000) == 0x7F800000 then return 0 end
    return ffi.cast("const float *", pointer)[0]
end

-- A number of an event that can be a position in a list.
local function entry(list, position) return type(position) == "number" and list[position] or nil end

local function count(powerups)
    return powerups.first ~= nil and tonumber(powerups.last - powerups.first) or 0
end

-- The position in game.items of what a kart holds, or 0.
local function held_item(kart)
    local number = count(kart.picked)
    return number > 0 and item_numbers[game.item_of(kart.picked.first[number - 1].name)] or 0
end

local function has_effect(kart, name)
    for i = 0, count(kart.active) - 1 do
        if game.text(kart.active.first[i].name) == name then return true end
    end
    return false
end

-- The track of the race, or nil while there is none.
local function race_track()
    if race then return game.track() end
end

-- The own kart. After the finish a computer kart drives on for it.
local function own_kart()
    local track = race_track()
    if not track then return end
    if track.replacements[0] ~= nil then return track.replacements[0] end
    if track.players[0] ~= nil then return track.players[0] end
end

local function is_own(kart)
    local own = own_kart()
    return own ~= nil and kart == own
end

local function puppet_of(kart) return race and puppets[address(kart)] end

-- Start

local function set_variable(name, value) call.set_variable(game.application(), name, game.to_name(value)) end

local adapter = {
    id = "mhk_1",
    language = "de",
    drivers = DRIVERS,
    tracks = game.track_names,
    kart_length = 20,
    menu = menu.show,
}

function adapter.start(new_race)
    race, puppets = new_race, {}
    going, released, leaving, track_seen, track_prepared, finish_time = false, false, false, false, false, nil
    last_place, velocity.x, velocity.y = nil, 0, 0

    menu.close()
    local application, game_menu = game.application(), game.menu()
    before_race = {mode = application.mode}
    for _, name in ipairs {"Track", "Player1:Character"} do
        before_race[name] = game.text(call.get_variable(application, name))
    end
    application.mode = 2
    set_variable("Player1:Character", DRIVERS[race.slots[race.local_slot].driver] or DRIVERS[1])
    set_variable("Track", ("Track:%d"):format(clamp(race.track, 1, TRACKS)))
    game_menu.orders = bit.bor(game_menu.orders, 4)
end

-- Runs in the menu, after the end of the race.
local function forget_race()
    game.application().mode = before_race.mode
    for _, name in ipairs {"Track", "Player1:Character"} do
        -- Before the first choice in the menu there is nothing to put back.
        if before_race[name] ~= "" then set_variable(name, before_race[name]) end
    end
    race, puppets, before_race = nil, nil, nil
end

-- How far along a line the nearest place to a point is, from 0 to 1.
local function along(x, y, from_x, from_y, to_x, to_y)
    local dx, dy = to_x - from_x, to_y - from_y
    return ((x - from_x) * dx + (y - from_y) * dy) / math.max(dx * dx + dy * dy, 1)
end

local function between(from, to, part) return from + (to - from) * part end

-- The game crashes with a kart that is not on the road, and the road can have a curve or be narrow behind the last places
-- of the game. So this moves a place to the nearest one on the road that is not at its edge.
local function to_road(road, x, y)
    local best_x, best_y, best
    for i = 0, tonumber(road.chunks_end - road.chunks) - 1 do
        local a = road.chunks[i]
        local b = road.chunks[a.next]
        local part = clamp(along(x, y, (a.left_x + a.right_x) / 2, (a.left_y + a.right_y) / 2,
                                 (b.left_x + b.right_x) / 2, (b.left_y + b.right_y) / 2), 0.05, 0.95)
        local left_x, left_y = between(a.left_x, b.left_x, part), between(a.left_y, b.left_y, part)
        local right_x, right_y = between(a.right_x, b.right_x, part), between(a.right_y, b.right_y, part)
        local side = clamp(along(x, y, left_x, left_y, right_x, right_y), 0.2, 0.8)
        local px, py = between(left_x, right_x, side), between(left_y, right_y, side)
        local distance = (px - x) ^ 2 + (py - y) ^ 2
        if not best or distance < best then best_x, best_y, best = px, py, distance end
    end
    return best_x, best_y
end

local function grid_place(track, slot)
    local number = GRID[slot]
    if number then
        local object = call.find_object(track, game.to_name("StartPosition:" .. number))
        if object == nil then error("the track has no start position " .. number) end
        return place_of(object)
    end
    -- One row is as long as from 2 to 4 and from 3 to 5. On a short grid these are too close for one more row.
    local ax, ay = grid_place(track, slot - 4)
    local bx, by, height = grid_place(track, slot - 2)
    local dx, dy = bx - ax, by - ay
    local longer = math.max(1, ROW / math.sqrt(dx * dx + dy * dy))
    local x, y = to_road(track.road, bx + dx * longer, by + dy * longer)
    return x, y, height
end

-- While a track loads, the game makes a kart for each of the five drivers. The one of the player becomes all karts of the
-- race, and the others none.
idlemod.hook(game.symbols.functions.create_kart, function(original, track, driver, kind, place_kind, x, y, height,
                                                          rotation_kind, yaw)
    if not race or track.state ~= 1 then
        return original(track, driver, kind, place_kind, x, y, height, rotation_kind, yaw)
    end
    if game.text(kind) ~= "player" then return nil end
    track.laps = race.laps
    local own
    for i, slot in ipairs(race.slots) do
        local gx, gy, gheight = grid_place(track, i)
        local kart = original(track, game.to_name(DRIVERS[slot.driver] or DRIVERS[1]),
                              slot.is_local and kind or ffi.cast("mhk_string *", game.to_name("Opponent")),
                              place_kind, gx, gy, gheight, rotation_kind, yaw)
        if slot.is_local then
            own = kart
        else
            local puppet = {slot = i, kart = kart, hits = {}, hidden = false, animation = 0}
            puppets[address(kart)], puppets[-i] = puppet, puppet
        end
    end
    return own
end)

function adapter.go() going = true end

function adapter.phase()
    if not race then return game.menu() and "menu" or "busy" end
    local track = game.track()
    if not track then
        if (track_seen or leaving) and game.menu() then
            forget_race()
            return "menu"
        end
        return leaving and "busy" or "loading"
    end
    track_seen = true
    if leaving then return "busy" end
    if track.state == 1 or track.state == 2 then return "loading" end
    if finish_time then return "finished" end
    return going and "racing" or "ready"
end

function adapter.leave()
    if not race then return end
    leaving = true
    local game_menu = game.menu()
    if game_menu and not track_seen then game_menu.orders = bit.band(game_menu.orders, bit.bnot(4)) end
end

-- The own kart

function adapter.read(_, state)
    local track, kart = race_track(), own_kart()
    if not kart then return end
    state.x, state.z, state.y = place_of(kart)
    local yaw = math.rad(yaw_of(kart) % 360)
    state.qx, state.qy, state.qz, state.qw = 0, math.sin(yaw / 2), 0, math.cos(yaw / 2)
    state.vx, state.vy, state.vz = velocity.x, 0, velocity.y
    state.progress = track.laps - call.way_to_finish(track, kart) / track.road.length
    state.lap = clamp(kart.laps - kart.lap_offset - 1, 0, 100)
    state.item = held_item(kart)

    local extra = ffi.cast("mhk_1_state *", state.extra)
    extra.chunk = kart.chunk.number
    extra.laps, extra.lap_offset = kart.laps, kart.lap_offset
    extra.animation = animation_numbers[game.text(kart.entity.animation)] or 0
    extra.kart_state = kart.state
    extra.speed, extra.turn = kart.speed * kart.speed_factor, kart.turn
end

function adapter.time() return finish_time or 0 end

-- Items go to the others when the kart uses them.
idlemod.hook(game.symbols.functions.use_item, function(original, kart, text)
    if not race or not is_own(kart) then return original(kart, text) end
    local item, number = held_item(kart), count(kart.picked)
    original(kart, text)
    if item > 0 and count(kart.picked) < number then race:send("use", {item = item}) end
end)

-- The other karts

local function set_animation(puppet, kart, number, turn)
    local animation, entity = ANIMATIONS[number], kart.entity
    if not animation then return end
    local class = entity.class_address
    local wrong = game.text(entity.animation) ~= animation[1]:lower()
    if puppet.animation ~= number or wrong or animation.loop and class.is_animating(entity) == 0 then
        puppet.animation = number
        class.stop_animation(entity)
        class.animate(entity, game.to_name(animation[1]), 1, 1)
    end
    if animation.steers then class.set_animation_frame(entity, class.animation_frames(entity) * math.abs(turn)) end
end

local function set_hidden(puppet, kart, hidden)
    if puppet.hidden == hidden then return end
    puppet.hidden = hidden
    kart.hidden = kart.hidden + (hidden and 1 or -1)
end

local function remove_from_list(track, index)
    for i = index, tonumber(track.karts_end - track.karts) - 2 do track.karts[i] = track.karts[i + 1] end
    track.karts_end = track.karts_end - 1
end

-- An effect can take a kart out of the list of the ones that can be hit. The game puts it back when the kart respawns, but
-- a puppet does not do that by itself. Some effects add it at their end, also if it is in the list already.
local function keep_in_list(puppet, track, kart, now)
    local is_listed = false
    for i = tonumber(track.karts_end - track.karts) - 1, 0, -1 do
        if track.karts[i] == kart then
            if is_listed then remove_from_list(track, i) end
            is_listed = true
        end
    end
    puppet.missing_since = not is_listed and (puppet.missing_since or now) or nil
    if not is_listed and now - puppet.missing_since > 2 then call.add_kart(track, kart) end
end

local function remove_puppet(puppet, track, kart)
    puppet.gone = true
    set_hidden(puppet, kart, true)
    call.drop_items(kart)
    call.silence(kart)
    kart.laps = -1000 -- behind everybody
    for i = tonumber(track.karts_end - track.karts) - 1, 0, -1 do
        if track.karts[i] == kart then remove_from_list(track, i) end
    end
end

local function hold_item(puppet, kart, item, now)
    if held_item(kart) == item or now - (puppet.used or -1) < 0.5 then return end
    if item == 0 then return call.drop_items(kart) end
    granting = true
    game.give(kart, game.items[item])
    granting = false
end

local function move_puppet(puppet, kart)
    local track, now = game.track(), game.application().time
    if puppet.gone then return end
    if race.slots[puppet.slot].left then return remove_puppet(puppet, track, kart) end
    local state = race:state(puppet.slot)
    if not state then
        kart.speed, kart.turn = 0, 0
        return call.update_kart(kart)
    end
    puppet.known = true

    local extra, road = ffi.cast("mhk_1_state *", state.extra), track.road
    local speed = clamp(finite(state.extra + ffi.offsetof("mhk_1_state", "speed")), -3, 3)
    local turn = clamp(finite(state.extra + ffi.offsetof("mhk_1_state", "turn")), -1, 1)
    local class = kart.entity.class_address
    new_place.x, new_place.y, new_place.height = state.x, state.z, state.y
    new_rotation.yaw = math.deg(2 * math.atan2(state.qy, state.qw))
    if extra.chunk >= 0 and extra.chunk < road.chunks_end - road.chunks then kart.chunk = road.chunks[extra.chunk] end
    kart.laps, kart.lap_offset = clamp(extra.laps, -1, 100), clamp(extra.lap_offset, -5, 5)
    class.set_position(kart.entity, new_place)
    class.set_yaw(kart.entity, new_rotation)

    -- The game updates the items and the sound of the kart, but does not move it.
    local maximum_speed, maximum_turn = kart.maximum_speed, kart.maximum_turn
    local item_animation = kart.item_animation.text.length
    kart.maximum_speed, kart.maximum_turn, kart.item_animation.text.length = 0, 0, 0
    kart.push_x, kart.push_y, kart.spin, kart.extra_acceleration = 0, 0, 0, 0
    kart.speed, kart.turn, kart.state = speed, turn, 5
    call.update_kart(kart)
    kart.maximum_speed, kart.maximum_turn = maximum_speed, maximum_turn
    if kart.item_animation.text.length == 0 then kart.item_animation.text.length = item_animation end
    class.set_position(kart.entity, new_place)
    class.set_yaw(kart.entity, new_rotation)
    -- After a collision the game puts both karts back to their last places. Two karts would hold each other for ever if
    -- that was not the way that the owner of this one really drove, and a jump has no way at all.
    local is_jump = not puppet.x or math.abs(state.x - puppet.x) + math.abs(state.z - puppet.y) > adapter.kart_length
    kart.last_x, kart.last_y = is_jump and state.x or puppet.x, is_jump and state.z or puppet.y
    puppet.x, puppet.y = state.x, state.z
    kart.speed, kart.turn, kart.state = kart.speed_factor > 0 and speed / kart.speed_factor or 0, turn, 1

    hold_item(puppet, kart, clamp(state.item, 0, #game.items), now)
    set_animation(puppet, kart, extra.animation, turn)
    set_hidden(puppet, kart, extra.kart_state == 3)
    keep_in_list(puppet, track, kart, now)
end

idlemod.hook(game.symbols.functions.update_opponent, function(original, kart)
    local puppet = puppet_of(kart)
    if puppet then return move_puppet(puppet, kart) end
    original(kart)
end)

-- Walls, falls and laps of a puppet come from its owner, and so does what it does after a trap.
idlemod.hook(game.symbols.functions.follow_road, function(original, road, kart, chunk)
    local puppet = puppet_of(kart)
    if not puppet or not puppet.known then original(road, kart, chunk) end
end)
idlemod.hook(game.symbols.functions.set_kart_state, function(original, kart, state)
    if not puppet_of(kart) then original(kart, state) end
end)
idlemod.hook(game.symbols.functions.respawn, function(original, kart)
    if not puppet_of(kart) then original(kart) end
end)

-- Shots create their effect directly, and traps with pick_up. A trap has no effect on a kart with a shield.
idlemod.hook(game.symbols.functions.create_powerup, function(original, name, kart)
    local powerup = original(name, kart)
    local effect = race and effect_numbers[game.text(name)]
    if effect then
        local puppet = puppet_of(kart)
        if puppet then
            puppet.hits[effect] = game.application().time
        elseif not picking_up and is_own(kart) then
            race:send("hit", {effect = effect})
        end
    end
    return powerup
end)

idlemod.hook(game.symbols.pick_up, function(original, kart, name)
    if not race then return original(kart, name) end
    kart = ffi.cast("mhk_kart *", kart)
    local text = game.text(name)
    local box = text:find("^pickup:") ~= nil
    if box and not granting and (puppet_of(kart) or finish_time and is_own(kart)) then return nil end
    picking_up = true
    local powerup = original(kart, name)
    picking_up = false
    if powerup ~= nil and effect_numbers[text] and is_own(kart) then
        race:send("hit", {effect = effect_numbers[text]})
    end
    return powerup
end)

local function remove_trap(track, kart, name)
    local x, y = place_of(kart)
    local nearest, nearest_distance
    local node = track.pickups.next
    while node ~= track.pickups do
        local trap = ffi.cast("mhk_pickup *", node.object)
        if game.text(trap.powerup) == name then
            local tx, ty = place_of(trap)
            local distance = math.sqrt((tx - x) ^ 2 + (ty - y) ^ 2)
            if distance < (nearest_distance or TRAP_RADIUS) then nearest, nearest_distance = trap, distance end
        end
        node = node.next
    end
    if not nearest then return end
    call.remove_pickup(track, nearest)
    call.remove_object(track, nearest)
    local delete = ffi.cast("void (__thiscall ***)(void *, int)", nearest)[0][0]
    delete(nearest, 1)
end

function adapter.receive(_, slot, kind, values)
    local puppet, track = puppets[-slot], game.track()
    if not puppet or not puppet.known or puppet.gone or not track or track.state < 4 then return end
    local kart, now = puppet.kart, game.application().time
    if kind == "use" then
        local item = entry(game.items, values.item)
        if not item or kart.hidden > 0 then return end
        puppet.used = now
        granting = true
        if held_item(kart) ~= values.item then game.give(kart, item) end
        call.use_item(kart, "")
        granting = false
    elseif kind == "hit" then
        local name = entry(EFFECTS, values.effect)
        if not name or has_effect(kart, name) or now - (puppet.hits[values.effect] or -100) < REPEATED_HIT then return end
        if values.effect <= TRAPS then remove_trap(track, kart, name) end
        -- The owner already knows that nothing protected the kart.
        local driving_time, invincible = kart.driving_time, kart.invincible
        kart.driving_time, kart.invincible = 1000, 0
        pick_up(kart, game.to_name(name))
        kart.driving_time, kart.invincible = driving_time, kart.invincible + invincible
    end
end

function adapter.nametag(_, slot)
    local puppet = puppets and puppets[-slot]
    if not puppet or puppet.gone or puppet.hidden or not race_track() then return end
    local view, projection = idlemod.transforms()
    if not view then return end
    local x, y, height = place_of(puppet.kart)
    return geometry.project(view, projection, x, height + NAMETAG_HEIGHT, y)
end

-- The track

local function measure_velocity(track)
    local kart, seconds = own_kart(), game.application().frame_time
    if not kart or seconds <= 0 then return end
    local x, y = place_of(kart)
    if last_place then
        velocity.x = clamp((x - last_place.x) / seconds, -3000, 3000)
        velocity.y = clamp((y - last_place.y) / seconds, -3000, 3000)
    end
    last_place = {x = x, y = y}
end

idlemod.hook(game.symbols.functions.update_track, function(original, track)
    if not race then return original(track) end
    local application = game.application()
    if leaving and track.state ~= 7 then
        call.command(track, game.to_name(QUIT))
    elseif track.state == 3 and not released then
        if not track_prepared then
            track_prepared = true
            menu.prepare_track(track, track.laps)
        end
        released = going
        track.start_time = application.time + COUNTDOWN + (going and 0 or 0.9)
    end
    original(track)
    if game.track() ~= track then return end -- it is over and deleted
    if track.state == 5 then
        -- The menu is open, but the race goes on.
        call.touch_pickups(track)
        call.touch_karts(track)
        call.touch_karts(track)
    end
    measure_velocity(track)
    menu.draw_hud(track)
end)

idlemod.hook(game.symbols.functions.set_track_state, function(original, track, state)
    if race and state == 8 then
        -- The game would show the finish for 3 seconds and then its results. The track stays in the race instead.
        local application = game.application()
        finish_time = finish_time or application.time - track.race_time
        return
    end
    original(track, state)
end)

idlemod.hook(game.symbols.functions.pause, function(original, application, stop)
    if not race then original(application, stop) end
end)

for _, name in ipairs {"save_classic_results", "save_extra_results"} do
    idlemod.hook(game.symbols.functions[name], function(original, track)
        if not race then original(track) end
    end)
end

-- The menu of the track asks whether to restart, and "no" goes to the main menu. In a race it asks whether to leave, so
-- "yes" goes to the screen of the lobby, and "no" closes the question.
idlemod.hook(game.symbols.functions.command, function(original, track, command)
    local text = race and game.text(command) or ""
    if text == "menu:start:main" then command = game.to_name("closepopup")
    elseif text:find("^menu:") then command = game.to_name(QUIT) end
    original(track, command)
end)

require("online.multiplayer").run(adapter)

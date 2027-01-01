-- Online races for Moorhuhn Kart 2: how the shared code in runtime/lua/multiplayer.lua starts a race in this game, and
-- how the karts of the others come from the network. Every player is kart 0 of the own game. The game thinks that the
-- others are computer karts, but they do not think, count laps, take items or get hit by themselves.
local ffi = require "ffi"
local geometry = require "lib.geometry"
local mp = require "online.multiplayer"
local hud = require "games.mhk_2.hud"
local mhk2 = idlemod.game
local folder = ...
local symbols, items = mhk2.symbols, mhk2.items

ffi.cdef [[
typedef struct {
    int8_t steering;
    uint8_t throttle, brake;
    uint8_t animation;
    int8_t active_item;
    uint8_t active_time;       /* tenths of a second that are left */
} mhk2_extra;
]]

local COUNTDOWN = 3.999        -- where the game starts to count
local LAST_LAP = 3 -- the game ends every race at this lap, so races with more or fewer laps start with a different number
local PHASE = {flight = 0, countdown = 1, race = 2, leave = 3, finished = 4}
local FINISHED = 3             -- car.state
local FELL, SET_BACK, SPUN = 15, 20, 24 -- car.animation
-- The driver only does these because of something that happened in the game of the other player.
local SPECIAL = {[10] = true, [11] = true, [FELL] = true, [SET_BACK] = true, [SPUN] = true}
local RUNNING = {[items.siren] = true, [items.shield] = true, [items.turbo] = true}
local HITS = {"fake powerup", "homing missile powerup", "glibber ball powerup", "x-field powerup", "black hole powerup"}

local adapter = {
    id = "mhk_2",
    drivers = {"Moorhuhn", "Lesshuhn", "Moorfrosch", "Pumpkin", "Schneemann", "Kröt", "Hank"},
    tracks = {"Moorhuhn X", "Winter", "Insel", "Ägypten", "Fabrik", "Bergwerk", "Burg", "Sumpf"},
    kart_length = 1.9,
    language = "de",
}

-- The other files of this mod hook the game too.
local menu_page = assert(loadfile(folder .. "\\menu.lua"))(adapter)
assert(loadfile(folder .. "\\hud.lua"))()

-- The race of the moment, from start() until the game is back in the menu.
local session

local function address(pointer) return tonumber(ffi.cast("uintptr_t", pointer)) end
local function limit(value, low, high) return math.max(low, math.min(high, value)) end

-- The number of karts in a race with computer karts.
local kart_count = {}
for count = 1, 6 do
    kart_count[count] = idlemod.patches{{0x409443, "BE 07 00 00 00", ("BE %02X 00 00 00"):format(count)}}
end
-- The game stands still while another window has the focus. With other players it has to go on.
local run_in_background = idlemod.patches{
    {0x4728F2, "C6 05 94 4F 5C 00 00", "C6 05 94 4F 5C 00 01"},
    {0x47296A, "C6 05 DE B0 87 00 00", "C6 05 DE B0 87 00 01"},
}

local send_message = idlemod.func(symbols.car_message)
local move_body = idlemod.func(symbols.move_body)
local update_frame = idlemod.func(symbols.update_frame)

function adapter.phase()
    if session then return session.phase end
    return mhk2.in_menu() and "menu" or "busy"
end

function adapter.start(race)
    menu_page:close()
    session = {race = race, phase = "loading", laps = race.laps,
               first_lap = LAST_LAP - race.laps, saved = mhk2.save_parameters(), puppets = {},
               karts = {}, messages = {}, hits = {}}
    local names = {"reset car", "respawn car", "start left", "start right"}
    for _, name in ipairs(names) do session.messages[mhk2.message(name)] = name end
    for kind, name in ipairs(HITS) do session.hits[mhk2.message(name)] = kind end

    if #race.slots < 7 then kart_count[#race.slots](true) end
    local parameters = mhk2.parameters()
    parameters.mode, parameters.championship = 1, 2
    parameters.engine_class, parameters.track = race.class - 1, race.track - 1
    for i = 0, 3 do parameters.tracks[i] = race.track - 1 end
    mhk2.start_race(mhk2.menu())

    -- The game has drawn lots for the drivers and the grid.
    local number = 1
    for slot, info in ipairs(race.slots) do
        local kart = 0
        if slot ~= race.local_slot then kart, number = number, number + 1 end
        session.karts[slot] = kart
        parameters.drivers[kart], parameters.grid[slot - 1] = info.driver - 1, kart
    end
end

function adapter.go() session.going = true end

function adapter.leave()
    if session then session.leaving = true end
end

function adapter.time() return session.time end

local function end_session()
    mhk2.restore_parameters(session.saved)
    if #session.race.slots < 7 then kart_count[#session.race.slots](false) end
    session = nil
end

function adapter.menu(view)
    run_in_background(view ~= nil or session ~= nil)
    menu_page:show(view)
end

-- The own kart ---------------------------------------------------------------------------------------------------------

function adapter.read(_, state)
    local car = session.own
    if not car then return end
    local vehicle = car.vehicle
    local rows, body = vehicle.frame.matrix.rows, vehicle.object.body
    local velocity = body.pool.arrays.velocities[body.index]
    state.x, state.y, state.z = rows[3][0], rows[3][1], rows[3][2]
    state.qx, state.qy, state.qz, state.qw = geometry.to_quaternion(rows[0][0], rows[0][1], rows[0][2], rows[1][0],
                                                                  rows[1][1], rows[1][2], rows[2][0], rows[2][1],
                                                                  rows[2][2])
    state.vx, state.vy, state.vz = velocity.x, velocity.y, velocity.z
    state.progress, state.lap = car.progress, car.laps - session.first_lap
    state.item = car.held_item

    local extra, controller = ffi.cast("mhk2_extra *", state.extra), car.controller
    extra.steering = limit(controller.steering, -1, 1) * 127
    extra.throttle, extra.brake = limit(controller.throttle, 0, 1) * 255, limit(controller.brake, 0, 1) * 255
    extra.animation = car.animation
    extra.active_item = car.active_item
    extra.active_time = limit(car.active_item_time * 10, 0, 255)
end

mhk2.on_powerup_used(function(car, item)
    if not session or car ~= session.own or RUNNING[item] then return end
    -- Beside the road, a rocket hits the kart that fires it.
    if item == items.rocket and not car.on_road then return end
    session.race:send("item", {item = item, back = car.looks_back,
                               x = car.position[0], y = car.position[1], z = car.position[2],
                               a = car.rotation[0], b = car.rotation[1], c = car.rotation[2], d = car.rotation[3]})
end)

-- The karts of the others ----------------------------------------------------------------------------------------------

local function puppet_of(car) return session and session.puppets[address(car)] end

local function animate(car, animation)
    local model = ffi.cast("uint8_t *", car.model)
    ffi.cast("void (__thiscall *)(void *, int, float)", car.model[0][0x50 / 4])(model, animation, 0)
    local player = ffi.cast("void ***", model + 0x94)
    car.animation, car.animation_time = animation, 0
    ffi.cast("void (__thiscall *)(void *, float)", player[0][0])(player, 0)
end

local function stop(sound)
    if sound ~= nil then ffi.cast("void (__thiscall *)(void *, float)", sound[0][0x38 / 4])(sound, 0) end
end

-- Puts a kart to a place, like the game does when it sets a kart back.
local function place(car, rotation, x, y, z, vx, vy, vz)
    local vehicle = car.vehicle
    local frame, matrix = vehicle.frame, vehicle.object.matrix
    for _, to in ipairs{matrix.rows, frame.matrix.rows} do
        for i = 0, 2 do
            for k = 0, 2 do to[i][k] = rotation[i * 3 + k + 1] end
        end
        to[3][0], to[3][1], to[3][2] = x, y, z
    end
    update_frame(frame)
    move_body(vehicle, 0)
    local body = vehicle.object.body
    local velocity = body.pool.arrays.velocities[body.index]
    velocity.x, velocity.y, velocity.z = vx, vy, vz
    velocity.turn_x, velocity.turn_y, velocity.turn_z = 0, 0, 0
end

-- Far below the track, where nothing is.
local UPRIGHT = {1, 0, 0, 0, 1, 0, 0, 0, 1}
local function hide(puppet)
    local car = puppet.car
    if not puppet.hidden then
        puppet.hidden = true
        mhk2.end_powerup(car)
        stop(car.engine_sound)
        stop(car.ground_sound)
        car.progress = -1
    end
    local x, y, z = 200 * car.number, -5000, 0
    place(car, UPRIGHT, x, y, z, 0, 0, 0)
    car.position[0], car.position[1], car.position[2] = x, y, z
end

idlemod.hook(symbols.update_physics, function(original, physics, seconds)
    original(physics, seconds)
    if not session then return end
    for _, puppet in pairs(session.puppets) do
        if session.race.slots[puppet.slot].left then
            hide(puppet)
        else
            local state = session.race:state(puppet.slot)
            if state then
                puppet.state = puppet.state or ffi.new("mp_state")
                ffi.copy(puppet.state, state, ffi.sizeof("mp_state"))
                place(puppet.car, {geometry.to_matrix(state.qx, state.qy, state.qz, state.qw)}, state.x, state.y, state.z,
                      state.vx, state.vy, state.vz)
            end
        end
    end
end)

idlemod.hook(symbols.update_computer, function(original, controller, seconds)
    local puppet = puppet_of(controller.car)
    if not puppet then return original(controller, seconds) end
    controller.throttle, controller.brake, controller.steering, controller.use_item = 0, 0, 0, false
    if puppet.state then
        local extra = ffi.cast("mhk2_extra *", puppet.state.extra)
        controller.steering = extra.steering / 127
        controller.throttle, controller.brake = extra.throttle / 255, extra.brake / 255
    end
end)

-- The siren, the shield and the turbo run as long as they do for the owner.
local function follow_active_item(car, extra)
    local item = RUNNING[extra.active_item] and extra.active_item or items.none
    if item ~= car.active_item then
        if car.active_item ~= items.none then mhk2.end_powerup(car) end
        if item ~= items.none then mhk2.use_powerup(car, item) end
    end
    if item ~= items.none then car.active_item_time = math.max(extra.active_time / 10, 0.2) end
end

idlemod.hook(symbols.update_car, function(original, car, seconds)
    local puppet = puppet_of(car)
    if not puppet then return original(car, seconds) end
    if puppet.hidden then return end
    local state = puppet.state
    -- The game looks if a wall is on the way since the last picture, and if the kart touches water or a border. The owner
    -- does this for the kart.
    ffi.copy(car.position_before, car.position, 12)
    car.vehicle.touched_count = 0
    car.held_item, car.start_result = items.none, 0
    if state then
        local extra = ffi.cast("mhk2_extra *", state.extra)
        car.laps = session.first_lap + limit(state.lap, 0, session.laps)
        follow_active_item(car, extra)
        if extra.animation ~= puppet.animation then
            puppet.animation = extra.animation
            if SPECIAL[extra.animation] and car.animation ~= extra.animation then animate(car, extra.animation) end
        end
    end
    original(car, seconds)
    if state then car.progress = state.progress end
end)

idlemod.hook(symbols.draw_car, function(original, car)
    local puppet = puppet_of(car)
    if not (puppet and puppet.hidden) then original(car) end
end)

-- A kart of the others takes a box, but what is in it does not matter here.
idlemod.hook(symbols.take_box, function(original, manager, message, number)
    if session and number > 0 then return 0 end
    return original(manager, message, number)
end)

-- Messages to a kart ---------------------------------------------------------------------------------------------------

local function is_protected(car)
    return car.active_item == items.siren or car.active_item == items.shield or car.animation == SET_BACK
end

local showing = false -- while a hit of another player goes to the kart
idlemod.hook(symbols.car_message, function(original, this, message, text)
    if not session or showing then return original(this, message, text) end
    local car = ffi.cast("mhk2_car *", this - 0x2C)
    local kind = session.hits[message]
    if puppet_of(car) then return kind and is_protected(car) and 1 or 0 end

    local is_hit = kind and not is_protected(car)
    local laps, best = car.laps, car.best_lap
    local result = original(this, message, text)
    if is_hit then session.race:send("hit", {kind = kind}) end
    -- The list of lap times starts at lap 0, and the best time is in front of it.
    if laps == -1 and car.laps == 0 and best > 0 then car.best_lap = math.min(best, car.best_lap) end
    return result
end)

local receive = {}

function receive.hit(car, values)
    local name = HITS[values.kind]
    if not name then return end
    mhk2.end_powerup(car)
    if car.animation == SET_BACK then car.animation = 0 end
    showing = true
    send_message(ffi.cast("uint8_t *", car) + 0x2C, mhk2.message(name), nil)
    showing = false
end

local function numbers(values, names)
    local list = {}
    for i, name in ipairs(names) do
        local value = values[name]
        if type(value) ~= "number" or not (math.abs(value) < 10000) then return end
        list[i] = value
    end
    return list
end

-- The item starts from the place where the owner used it.
function receive.item(car, values)
    local item = values.item
    if type(item) ~= "number" or not mhk2.item_names[item] or item < 0 or RUNNING[item] then return end
    local position, rotation = numbers(values, {"x", "y", "z"}), numbers(values, {"a", "b", "c", "d"})
    if not position or not rotation then return end
    local length = math.sqrt(rotation[1] ^ 2 + rotation[2] ^ 2 + rotation[3] ^ 2 + rotation[4] ^ 2)
    if not (length > 0.9 and length < 1.1) then return end

    local old = ffi.new("float[7]")
    ffi.copy(old, car.position, 28)
    for i = 0, 2 do car.position[i] = position[i + 1] end
    for i = 0, 3 do car.rotation[i] = rotation[i + 1] end
    car.looks_back, car.on_road = values.back == true, true
    -- The new item takes the place of the siren, the shield or the turbo, like for the owner.
    mhk2.use_powerup(car, item)
    car.looks_back = false
    ffi.copy(car.position, old, 28)
end

function adapter.receive(_, slot, kind, values)
    if not session.own or session.phase == "ready" then return end
    for _, puppet in pairs(session.puppets) do
        if puppet.slot == slot and not puppet.hidden and receive[kind] then receive[kind](puppet.car, values) end
    end
end

-- The race -------------------------------------------------------------------------------------------------------------

-- The game puts the karts on the grid after the loading.
idlemod.hook(symbols.reset_race, function(original, race)
    if not session then return original(race) end
    original(race)
    local cars = mhk2.cars()
    for slot, number in pairs(session.karts) do
        local car = cars[number + 1]
        car.laps = session.first_lap
        if number > 0 then session.puppets[address(car)] = {car = car, slot = slot} end
    end
    session.own = cars[1]
end)

idlemod.hook(symbols.exit_race, function(original, race)
    if session then end_session() end
    return original(race)
end)

-- The menu page that opens when the window loses the focus.
idlemod.hook(symbols.race_event, function(original, ...)
    if not session then original(...) end
end)

idlemod.hook(symbols.estimate_times, function(original, manager)
    if not session then original(manager) end
end)

-- The computer drives the own kart after the finish, and then the game reads the second kart, also if there is none.
idlemod.hook(symbols.lead, function(original, manager, car)
    if session and #session.race.slots == 1 then return 0 end
    return original(manager, car)
end)

-- "Repeat the race" is not on the first page for a pause.
local PAUSE, PAUSE_WITH_REPEAT = 10, 11
idlemod.hook(symbols.set_page, function(original, menu, page)
    original(menu, session and page == PAUSE_WITH_REPEAT and PAUSE or page)
end)

local press_start, no_input = false, false
idlemod.hook(symbols.read_input, function(original, input, action)
    if no_input then return 0 end
    if press_start and ffi.string(action) == "menu select" then return 1 end
    return original(input, action)
end)

local LAP_TEXT = 100 -- "Lap %d/3"
idlemod.hook(symbols.get_text, function(original, texts, result, number, line)
    original(texts, result, number, line)
    if session and number == LAP_TEXT then
        local text = result.capacity == 15 and result.text or result.address
        for i = 0, result.length - 1 do
            if text[i] == 0x33 then text[i] = 0x30 + session.laps end
        end
    end
    return result
end)

local function before_update(race)
    if session.leaving and race.phase ~= PHASE.leave then
        race.phase, race.fade, race.brightness, race.paused = PHASE.leave, -1, 1, false
    end
    -- The flight over the track ends with a key.
    press_start = race.phase == PHASE.flight
    if race.phase == PHASE.countdown then
        if not session.going then race.countdown = COUNTDOWN end
        session.own.lap_time = 0 -- the clock of the first lap already runs on the start line
    end
end

local function after_update(race)
    local own, hud = session.own, mhk2.hud()
    if own.state >= FINISHED and not session.time then session.time = mhk2.car_manager().race_time end
    if race.phase == PHASE.finished then race.phase = PHASE.race end -- else the result pages come
    if session.time then own.held_item = items.none end

    if session.time then
        session.phase = "finished"
    elseif session.going then
        session.phase = "racing"
    elseif race.phase == PHASE.countdown then
        session.phase = "ready"
    end
    hud.time[0] = mhk2.car_manager().race_time
    hud.lap[0] = limit(own.laps - session.first_lap, 0, session.laps - 1)
end

idlemod.hook(symbols.update_race, function(original, race, seconds)
    if not session or not session.own then return original(race, seconds) end
    before_update(race)
    local result = original(race, seconds)
    press_start = false
    if race.paused then
        -- The game has only cared for the menu. The others drive on, so the race does too.
        race.paused, no_input = false, true
        original(race, seconds)
        race.paused, no_input = true, false
    end
    after_update(race)
    return result
end)

-- The name tags --------------------------------------------------------------------------------------------------------

function adapter.nametag(_, slot)
    if not session or not session.own then return end
    for _, puppet in pairs(session.puppets) do
        if puppet.slot == slot and not puppet.hidden then return hud.place_above(puppet.car) end
    end
end

mp.run(adapter)

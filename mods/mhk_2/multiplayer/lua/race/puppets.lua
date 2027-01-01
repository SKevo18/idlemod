-- The karts of the others. The game thinks that they are computer karts, but they do not think, count laps, take items
-- or get hit by themselves.
local ffi = require "ffi"
local geometry = require "lib.geometry"
local values = require "lib.values"
local our = require "mod.session"
local items = require "mod.race.items"
local states = require "mod.race.states"
local mhk2 = restomod.game
local symbols, animations = mhk2.symbols, mhk2.animations

local NONE = mhk2.items.none
-- The driver only does these because of something that happened in the game of the other player.
local SPECIAL = {
    [10] = true, [11] = true, [animations.fell] = true, [animations.set_back] = true, [animations.spun] = true,
}

local move_body = restomod.func(symbols.move_body)
local update_frame = restomod.func(symbols.update_frame)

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

restomod.hook(symbols.update_physics, function(original, physics, seconds)
    original(physics, seconds)
    local session = our.session
    if not session then return end
    for _, puppet in pairs(session.puppets) do
        if session.race.slots[puppet.slot].left then
            hide(puppet)
        else
            local state = session.race:state(puppet.slot)
            if state then
                puppet.state = puppet.state or ffi.new("mp_state")
                ffi.copy(puppet.state, state, ffi.sizeof("mp_state"))
                local rotation = {geometry.to_matrix(state.qx, state.qy, state.qz, state.qw)}
                place(puppet.car, rotation, state.x, state.y, state.z, state.vx, state.vy, state.vz)
            end
        end
    end
end)

restomod.hook(symbols.update_computer, function(original, controller, seconds)
    local puppet = our.puppet_of(controller.car)
    if not puppet then return original(controller, seconds) end
    controller.throttle, controller.brake, controller.steering, controller.use_item = 0, 0, 0, false
    if puppet.state then
        local extra = states.extra(puppet.state)
        controller.steering = extra.steering / 127
        controller.throttle, controller.brake = extra.throttle / 255, extra.brake / 255
    end
end)

-- The siren, the shield and the turbo run as long as they do for the owner.
local function follow_active_item(car, extra)
    local item = items.RUNNING[extra.active_item] and extra.active_item or NONE
    if item ~= car.active_item then
        if car.active_item ~= NONE then mhk2.end_powerup(car) end
        if item ~= NONE then mhk2.use_powerup(car, item) end
    end
    if item ~= NONE then car.active_item_time = math.max(extra.active_time / 10, 0.2) end
end

restomod.hook(symbols.update_car, function(original, car, seconds)
    local session, puppet = our.session, our.puppet_of(car)
    if not puppet then return original(car, seconds) end
    if puppet.hidden then return end
    local state = puppet.state
    -- The game looks if a wall is on the way since the last picture, and if the kart touches water or a border. The
    -- owner does this for the kart.
    ffi.copy(car.position_before, car.position, 12)
    car.vehicle.touched_count = 0
    car.held_item, car.start_result = NONE, 0
    if state then
        local extra = states.extra(state)
        car.laps = session.first_lap + values.clamp(state.lap, 0, session.laps)
        follow_active_item(car, extra)
        if extra.animation ~= puppet.animation then
            puppet.animation = extra.animation
            if SPECIAL[extra.animation] and car.animation ~= extra.animation then animate(car, extra.animation) end
        end
    end
    original(car, seconds)
    if state then car.progress = state.progress end
end)

restomod.hook(symbols.draw_car, function(original, car)
    local puppet = our.puppet_of(car)
    if not (puppet and puppet.hidden) then original(car) end
end)

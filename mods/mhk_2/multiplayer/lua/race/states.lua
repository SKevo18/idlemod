-- What a player sends about the own kart many times a second. The place and the speed are in mp_state of the shared
-- code, and the rest is in mhk2_extra.
local ffi = require "ffi"
local geometry = require "lib.geometry"
local values = require "lib.values"
local our = require "mod.session"

ffi.cdef [[
typedef struct {
    int8_t steering;
    uint8_t throttle, brake;
    uint8_t animation;
    int8_t active_item;
    uint8_t active_time;       /* tenths of a second that are left */
} mhk2_extra;
]]

local states = {}

function states.extra(state) return ffi.cast("mhk2_extra *", state.extra) end

function states.read(_, state)
    local session = our.session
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

    local extra, controller = states.extra(state), car.controller
    extra.steering = values.clamp(controller.steering, -1, 1) * 127
    extra.throttle = values.clamp(controller.throttle, 0, 1) * 255
    extra.brake = values.clamp(controller.brake, 0, 1) * 255
    extra.animation = car.animation
    extra.active_item = car.active_item
    extra.active_time = values.clamp(car.active_item_time * 10, 0, 255)
end

return states

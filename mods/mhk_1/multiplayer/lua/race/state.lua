-- What the own kart tells the others in every state.

local ffi = require "ffi"
local session = require "mod.session"
local values = require "lib.values"
local karts = require "mod.race.kart"
local game = restomod.game
local call = game.functions
local clamp, place_of = values.clamp, karts.place_of

-- The part of a state that only this game knows.
ffi.cdef [[
typedef struct {
    int16_t chunk, laps, lap_offset;
    uint8_t animation, kart_state;
    float speed, turn;
} mhk_1_state;
]]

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
local animation_numbers = {}
for i, animation in ipairs(ANIMATIONS) do animation_numbers[animation[1]:lower()] = i end

local state = {ANIMATIONS = ANIMATIONS}
local last_place, velocity = nil, {x = 0, y = 0}

function state.reset() last_place, velocity.x, velocity.y = nil, 0, 0 end

-- Runs once for each picture.
function state.measure_velocity()
    local kart, seconds = session.own_kart(), game.application().frame_time
    if not kart or seconds <= 0 then return end
    local x, y = place_of(kart)
    if last_place then
        velocity.x = clamp((x - last_place.x) / seconds, -3000, 3000)
        velocity.y = clamp((y - last_place.y) / seconds, -3000, 3000)
    end
    last_place = {x = x, y = y}
end

function state.read(_, to)
    local track, kart = session.track(), session.own_kart()
    if not kart then return end
    to.x, to.z, to.y = place_of(kart)
    local yaw = math.rad(karts.yaw_of(kart) % 360)
    to.qx, to.qy, to.qz, to.qw = 0, math.sin(yaw / 2), 0, math.cos(yaw / 2)
    to.vx, to.vy, to.vz = velocity.x, 0, velocity.y
    to.progress = track.laps - call.way_to_finish(track, kart) / track.road.length
    to.lap = clamp(kart.laps - kart.lap_offset - 1, 0, 100)
    to.item = karts.held_item(kart)

    local extra = ffi.cast("mhk_1_state *", to.extra)
    extra.chunk = kart.chunk.number
    extra.laps, extra.lap_offset = kart.laps, kart.lap_offset
    extra.animation = animation_numbers[game.text(kart.entity.animation)] or 0
    extra.kart_state = kart.state
    extra.speed, extra.turn = kart.speed * kart.speed_factor, kart.turn
end

return state

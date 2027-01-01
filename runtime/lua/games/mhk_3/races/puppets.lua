-- Karts that nobody drives at this computer. They go where somebody else drives or has driven.

local ffi = require "ffi"
local geometry = require "lib.geometry"
local mhk3 = require "games.mhk_3"
local driving = require "games.mhk_3.races.driving"
local symbols, vector_of = mhk3.symbols, mhk3.vector_of

local add_normal = restomod.func(symbols.add_normal)

local STEP = driving.STEP
local NETWORK = 3                   -- in settings.controls
local OUT = -1000                   -- where the game puts karts that are out of a race

-- The field race is the race of races.start, from there until it is unloaded.
local puppets = {}

-- Asks a kart for itself if it is driven at this computer. The game only looks for hits and contacts of such karts.
local OWN_KART = 1
local puppet_methods = ffi.new("void *[11]")
ffi.copy(puppet_methods, ffi.cast("void *", 0x545468), ffi.sizeof(puppet_methods))
puppet_methods[OWN_KART] = ffi.cast("void *", 0x437850) -- returns 0
local net_methods = ffi.cast("void **", 0x5412F4)

-- Turns a kart that has just been loaded into a puppet, and gives it back before the race is unloaded.
function puppets.make(puppet, kart, settings)
    puppet.old_methods, puppet.old_controls = kart.methods, kart.controls
    puppet.controls = ffi.new("mhk3_net_controls", {methods = net_methods})
    kart.methods, kart.controls = puppet_methods, puppet.controls
    settings.controls[kart.number] = NETWORK
    local m, at = kart.matrix, kart.position
    puppet.home = {x = at.x, y = at.y, z = at.z, forward = {m[8], m[9], m[10]}}
    puppet.state, puppet.height, puppet.is_out = nil, nil, nil
end

function puppets.release(puppet, kart)
    kart.methods, kart.controls = puppet.old_methods, puppet.old_controls
end

-- Where a puppet has to be from the next step on. The height of the ground can be nil.
function puppets.follow(puppet, state, height)
    puppet.state, puppet.height = state, height
    puppet.controls.right = bit.band(state.flags, driving.RIGHT) ~= 0 and 1 or 0
    puppet.controls.left = bit.band(state.flags, driving.LEFT) ~= 0 and 1 or 0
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

    local is_reversing = state and bit.band(state.flags, driving.REVERSING) ~= 0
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

restomod.hook(symbols.move_kart, function(original, kart, time, seconds)
    local race = puppets.race
    local puppet = race and race.game and race.puppets[kart.number]
    if puppet then prepare(puppet, kart) end
    original(kart, time, seconds)
end)

-- Drivers of the same kind share one light, which no race of the game has. The last kart decides, so the one of the
-- player gets its light again at the end. A kart out of sight is at a dark place, and it takes the light of the player.
restomod.hook(symbols.light_karts, function(original, game)
    local race = puppets.race
    if not race or race.game ~= game then return original(game) end
    local player, places = game.karts[0].position, {}
    for number, puppet in pairs(race.puppets) do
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

return puppets

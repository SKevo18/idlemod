-- The karts that somebody else drives in races/init.lua, and what a recording or another player has to know of the own
-- kart.

local ffi = require "ffi"
local geometry = require "lib.geometry"
local mhk4 = require "games.mhk_4"

local SOLID = 16

local karts = {}

local matrix = ffi.new("float[16]")
local get_matrix = ffi.typeof("float *(__thiscall *)(mhk4_node *, float *, double, int)")

-- Fills the place, the rotation and the speed of an mp_state from a kart.
function karts.read(kart, state)
    local m = ffi.cast(get_matrix, kart.chassis.methods[4])(kart.chassis, matrix, 0, 1)
    state.x, state.y, state.z = m[12], m[13], m[14]
    state.qx, state.qy, state.qz, state.qw = geometry.to_quaternion(m[0], m[1], m[2], m[4], m[5], m[6],
                                                                     m[8], m[9], m[10])
    state.vx, state.vy, state.vz = kart.velocity[0], kart.velocity[1], kart.velocity[2]
end

-- Moves a kart of the LAN mode. The game turns the wheels and the driver for left and right itself.
function karts.move(kart, state, is_left, is_right)
    kart.x, kart.y, kart.z = state.x, state.y, state.z
    local ax, ay, az, _, _, _, cx, cy, cz = geometry.to_matrix(state.qx, state.qy, state.qz, state.qw)
    kart.side[0], kart.side[1], kart.side[2] = -ax, -ay, -az
    kart.forward[0], kart.forward[1], kart.forward[2] = cx, cy, cz
    kart.velocity[0], kart.velocity[1], kart.velocity[2] = state.vx, state.vy, state.vz
    kart.item = mhk4.items.none
    kart.controls.left, kart.controls.right = is_left and 1 or 0, is_right and 1 or 0
end

-- Returns x, y and the distance of the name of a kart in the picture, or nil if it is behind the camera.
function karts.nametag(kart)
    local view, projection = restomod.transforms()
    if view then return geometry.project(view, projection, kart.x, kart.y + 1.6, kart.z) end
end

-- Lets other karts drive through this one.
function karts.make_ghostly(kart)
    local function let_through(object)
        if object.geom ~= nil then object.geom.flags = bit.band(object.geom.flags, bit.bnot(SOLID)) end
    end
    for i = 0, kart.model.children_end - kart.model.children - 1 do
        local child = kart.model.children[i]
        if child.kind == 5 then let_through(child) end
    end
    let_through(kart.shell)
end

return karts

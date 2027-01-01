-- The places at the start and the karts of all players.

local ffi = require "ffi"
local session = require "mod.session"
local values = require "lib.values"
local place_of = require("mod.race.kart").place_of
local game = restomod.game
local call = game.functions
local clamp = values.clamp

-- The two places at the front are 1 and 6. The game has no places after 5, the rest is behind the last rows.
local GRID = {1, 6, 2, 3, 4, 5}
local ROW = 60 -- the smallest distance to the row in front, for karts 7 and 8

-- How far along a line the nearest place to a point is, from 0 to 1.
local function along(x, y, from_x, from_y, to_x, to_y)
    local dx, dy = to_x - from_x, to_y - from_y
    return ((x - from_x) * dx + (y - from_y) * dy) / math.max(dx * dx + dy * dy, 1)
end

local function between(from, to, part) return from + (to - from) * part end

-- The game crashes with a kart that is not on the road, and the road can have a curve or be narrow behind the last
-- places of the game. So this moves a place to the nearest one on the road that is not at its edge.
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

-- While a track loads, the game makes a kart for each of the five drivers. The one of the player becomes all karts of
-- the race, and the others none.
restomod.hook(game.symbols.functions.create_kart, function(original, track, driver, kind, place_kind, x, y, height,
                                                          rotation_kind, yaw)
    if not session.race or track.state ~= 1 then
        return original(track, driver, kind, place_kind, x, y, height, rotation_kind, yaw)
    end
    if game.text(kind) ~= "player" then return nil end
    track.laps = session.race.laps
    local own
    for i, slot in ipairs(session.race.slots) do
        local gx, gy, gheight = grid_place(track, i)
        local kart = original(track, game.to_name(game.drivers[slot.driver] or game.drivers[1]),
                              slot.is_local and kind or ffi.cast("mhk_string *", game.to_name("Opponent")),
                              place_kind, gx, gy, gheight, rotation_kind, yaw)
        if slot.is_local then
            own = kart
        else
            local puppet = {slot = i, kart = kart, hits = {}, hidden = false, animation = 0}
            session.puppets[values.address(kart)], session.puppets[-i] = puppet, puppet
        end
    end
    return own
end)

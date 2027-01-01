-- The karts of the others. A puppet follows the states of its owner and does nothing by itself.

local ffi = require "ffi"
local geometry = require "lib.geometry"
local session = require "mod.session"
local values = require "lib.values"
local items = require "mod.race.items"
local place_of = require("mod.race.kart").place_of
local ANIMATIONS = require("mod.race.state").ANIMATIONS
local game = restomod.game
local call = game.functions
local clamp, finite, puppet_of = values.clamp, values.finite, session.puppet_of

local NAMETAG_HEIGHT = 14

local puppets = {KART_LENGTH = 20}

local new_place, new_rotation = ffi.new("mhk_position", {1}), ffi.new("mhk_rotation", {2})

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

-- An effect can take a kart out of the list of the ones that can be hit. The game puts it back when the kart respawns,
-- but a puppet does not do that by itself. Some effects add it at their end, also if it is in the list already.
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

local function move_puppet(puppet, kart)
    local track, now = game.track(), game.application().time
    if puppet.gone then return end
    if session.race.slots[puppet.slot].left then return remove_puppet(puppet, track, kart) end
    local state = session.race:state(puppet.slot)
    if not state then
        kart.speed, kart.turn = 0, 0
        return call.update_kart(kart)
    end
    puppet.known = true

    local extra, road = ffi.cast("mhk_1_state *", state.extra), track.road
    local speed = clamp(finite(state.extra + ffi.offsetof("mhk_1_state", "speed")) or 0, -3, 3)
    local turn = clamp(finite(state.extra + ffi.offsetof("mhk_1_state", "turn")) or 0, -1, 1)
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
    local is_jump = not puppet.x or math.abs(state.x - puppet.x) + math.abs(state.z - puppet.y) > puppets.KART_LENGTH
    kart.last_x, kart.last_y = is_jump and state.x or puppet.x, is_jump and state.z or puppet.y
    puppet.x, puppet.y = state.x, state.z
    kart.speed, kart.turn, kart.state = kart.speed_factor > 0 and speed / kart.speed_factor or 0, turn, 1

    items.hold(puppet, kart, clamp(state.item, 0, #game.items), now)
    set_animation(puppet, kart, extra.animation, turn)
    set_hidden(puppet, kart, extra.kart_state == 3)
    keep_in_list(puppet, track, kart, now)
end

restomod.hook(game.symbols.functions.update_opponent, function(original, kart)
    local puppet = puppet_of(kart)
    if puppet then return move_puppet(puppet, kart) end
    original(kart)
end)

-- Walls, falls and laps of a puppet come from its owner, and so does what it does after a trap.
restomod.hook(game.symbols.functions.follow_road, function(original, road, kart, chunk)
    local puppet = puppet_of(kart)
    if not puppet or not puppet.known then original(road, kart, chunk) end
end)
restomod.hook(game.symbols.functions.set_kart_state, function(original, kart, state)
    if not puppet_of(kart) then original(kart, state) end
end)
restomod.hook(game.symbols.functions.respawn, function(original, kart)
    if not puppet_of(kart) then original(kart) end
end)

function puppets.nametag(_, slot)
    local puppet = session.puppets and session.puppets[-slot]
    if not puppet or puppet.gone or puppet.hidden or not session.track() then return end
    local view, projection = restomod.transforms()
    if not view then return end
    local x, y, height = place_of(puppet.kart)
    return geometry.project(view, projection, x, height + NAMETAG_HEIGHT, y)
end

return puppets

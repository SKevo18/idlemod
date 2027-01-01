-- How the kart of the player drives, with the zones that stop it and its speed.
local ffi = require "ffi"
local values = require "lib.values"
local mhk2, menu = restomod.game, restomod.menu

-- The zones of a track are meshes that stop a kart like a wall. The game writes down which ones a kart touches, and
-- then sets the kart back or lets it fall. "ignore" removes the contact before the physics uses it, "solid" only hides
-- it from the rest of the game. Opponents keep the zones, because they need them to get free again.
local zone_states = {"off", "ignore", "solid"}
local reset_zones = menu.mode("reset_zones", "Zones that set you back: normal, not there, or a wall", zone_states)
local fall_zones = menu.mode("fall_zones", "Gaps you fall into: normal, not there, or solid ground", zone_states)
local zones, own = {}, {} -- the changed zones by mesh address, and the vehicles of the players

local function add_zones(first, last, state)
    if state == "off" or first == nil then return end
    for i = 0, tonumber(last - first) - 1 do zones[first[i]] = state end
end

local function mesh_of(body, part)
    if part == 0xFFFF then return body end
    return ffi.cast("uint32_t **", body + 0x10)[0][part * 3]
end

local function is_ignored(contact)
    if own[contact.body_a] then return zones[mesh_of(contact.body_b, contact.part_b)] == "ignore" end
    if own[contact.body_b] then return zones[mesh_of(contact.body_a, contact.part_a)] == "ignore" end
end

-- Each place in the list has its own memory for the forces of a contact, and a pointer to it just before body_a. The
-- pointer stays when a contact moves, or else all karts and boxes start to jump until the next race loads.
local SIZE, AFTER_POINTER = ffi.sizeof("mhk2_contact"), ffi.offsetof("mhk2_contact", "body_a")
local function move(contacts, from, to)
    local source, target = ffi.cast("uint8_t *", contacts + from), ffi.cast("uint8_t *", contacts + to)
    ffi.copy(target, source, AFTER_POINTER - 4)
    ffi.copy(target + AFTER_POINTER, source + AFTER_POINTER, SIZE - AFTER_POINTER)
end

restomod.hook(mhk2.symbols.find_contacts, function(original, physics, near, near_count, contacts, room)
    local count = original(physics, near, near_count, contacts, room)
    if not next(zones) then return count end
    local kept = 0
    for i = 0, count - 1 do
        if not is_ignored(contacts[i]) then
            if kept < i then move(contacts, i, kept) end
            kept = kept + 1
        end
    end
    return kept
end)

restomod.hook(mhk2.symbols.note_contacts, function(original, physics)
    local result = original(physics)
    if next(zones) then
        for _, car in ipairs(mhk2.players()) do
            local vehicle, kept = car.vehicle, 0
            for i = 0, vehicle.touched_count - 1 do
                if not zones[vehicle.touched[i]] then
                    vehicle.touched[kept] = vehicle.touched[i]
                    kept = kept + 1
                end
            end
            vehicle.touched_count = kept
        end
    end
    return result
end)

menu.toggle("fast_respawn", "No waiting after the key for a respawn", restomod.patches{
    {0x430C63, "C7 86 3C 02 00 00 00 00 00 3F", "66 0F 1F 84 00 00 00 00 00 90"},
})

local speed = menu.number("speed", "Speed and acceleration of your kart",
                          {min = 0.5, max = 2.5, step = 0.25, value = 1})
restomod.hook(mhk2.symbols.drive, function(original, vehicle, seconds)
    if speed.value == 1 or not own[values.address(vehicle)] then return original(vehicle, seconds) end
    -- The turbo already accelerates by 5. With much more the kart turns over.
    local accel, top = vehicle.accel_factor, vehicle.speed_factor
    vehicle.accel_factor = math.min(accel * speed.value, math.max(accel, 5))
    vehicle.speed_factor = top * speed.value
    original(vehicle, seconds)
    vehicle.accel_factor, vehicle.speed_factor = accel, top
end)

restomod.on_frame(function()
    own, zones = {}, {}
    for _, car in ipairs(mhk2.players()) do
        own[values.address(car.vehicle)] = true
    end
    local track = mhk2.track()
    if track and next(own) then
        add_zones(track.borders, track.borders_end, reset_zones.state)
        add_zones(track.gaps, track.gaps_end, fall_zones.state)
    end
end)

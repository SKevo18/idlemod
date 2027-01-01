-- Test only: online races without a game. The adapter pretends to load, and its karts drive in circles that a camera
-- looks at from above. It works in every game.
local mp = require "online.multiplayer"

local LAPS_TIME, RADIUS = 12, 40
local phase, since, racing_since = "menu", 0, nil
local own_speed = 0.8 + restomod.time() % 1 * 0.4
fake = {events = {}, positions = {}, own = {}} -- for the test, see harness.py

local function enter(next) phase, since = next, restomod.time() end

local function own_place(race)
    local angle = (racing_since and restomod.time() - racing_since or 0) * own_speed * 0.5
    local radius = RADIUS + race.local_slot * 3
    return math.cos(angle) * radius, math.sin(angle) * radius, angle, radius
end

mp.run {
    id = "mhk_2",
    drivers = {"Moorhuhn"},
    kart_length = 2,
    language = "de",
    menu = function(view)
        fake.view = view
        function fake.row(id)
            for _, row in ipairs(view.rows) do if row.id == id then return row end end
        end
    end,
    phase = function()
        if phase == "loading" and restomod.time() - since > 1 then enter("ready") end
        if phase == "racing" and restomod.time() - since > LAPS_TIME / own_speed then enter("finished") end
        return phase
    end,
    start = function() enter("loading") end,
    go = function()
        enter("racing")
        racing_since = since
    end,
    read = function(race, state)
        local x, z, angle, radius = own_place(race)
        local speed = racing_since and phase == "racing" and radius * own_speed * 0.5 or 0
        state.x, state.z, state.progress = x, z, angle
        state.vx, state.vz = -math.sin(angle) * speed, math.cos(angle) * speed
        state.qy, state.qw = -math.sin(angle / 2), math.cos(angle / 2)
    end,
    receive = function(_, slot, kind, values) table.insert(fake.events, {slot, kind, values.id}) end,
    time = function() return LAPS_TIME / own_speed end,
    leave = function()
        racing_since = nil
        enter("menu")
    end,
    frame = function(race)
        fake.hud = mp.hud()
        for _, tag in ipairs(fake.hud.nametags) do restomod.draw.text(tag.x, tag.y - 16, tag.text, 14, true) end
        fake.own = {own_place(race)}
        for slot, info in ipairs(race.slots) do
            local state = not info.is_local and race:state(slot)
            if state then
                fake.positions[slot] = {state.x, state.z}
                restomod.draw.rectangle(400 + state.x * 5 - 5, 300 + state.z * 4 - 5, 10, 10, 0xFF00FF00)
            end
        end
    end,
    nametag = function(race, slot)
        local state = race:state(slot)
        return 400 + state.x * 5, 300 + state.z * 4 - 8, 20
    end,
}

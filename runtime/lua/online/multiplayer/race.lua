-- One online race: who takes part, and where the karts of the others are right now.

local ffi = require "ffi"
local motion = require "online.motion"

local SIZE = ffi.sizeof("mp_state")
local FLOATS = 11           -- at the start of the type, the adapter checks extra
local HISTORY = 12          -- states for each kart
local LONGEST_GUESS = 0.35  -- seconds that a kart goes on without news
local SMOOTHING = 7         -- a wrong guess shrinks by e^-7 in a second
local JUMP = 6              -- kart lengths; what is further away is a new place and not a wrong guess

local race = {}
race.__index = race

function race.new(client, message, adapter)
    local laps = assert(client.game.laps[message.laps], "the server sent a number of laps that does not exist")
    local self = setmetatable({client = client, number = message.race, track = message.track, laps = laps,
                               class = message.class, seed = message.seed, slots = {}, tracks = {},
                               length = adapter.kart_length or 1}, race)
    for i, info in ipairs(message.slots) do
        self.slots[i] = {name = info.name, driver = info.driver, is_local = info.id == client.id, left = false}
        self.tracks[i] = {history = {}, shown = ffi.new("mp_state"), error = {0, 0, 0}}
        if self.slots[i].is_local then self.local_slot = i end
    end
    return self
end

function race:send(kind, values)
    self.client:say {t = "event", race = self.number, kind = kind, values = values}
end

-- Reads a state from the network, or returns nil if a game could not work with it.
local function parse(body)
    if #body ~= SIZE then return end
    local state = ffi.new("mp_state")
    ffi.copy(state, body, SIZE)
    local floats, bits = ffi.cast("const float *", state), ffi.cast("const uint32_t *", state)
    for i = 0, FLOATS - 1 do
        -- Looks at the bits first, because LuaJIT keeps its own values in a NaN, and reading one could crash the game.
        if bit.band(bits[i], 0x7F800000) == 0x7F800000 or math.abs(floats[i]) > 1e7 then return end
    end
    local length = math.sqrt(state.qx ^ 2 + state.qy ^ 2 + state.qz ^ 2 + state.qw ^ 2)
    if length < 0.5 or length > 2 then return end
    state.qx, state.qy, state.qz, state.qw = state.qx / length, state.qy / length, state.qz / length, state.qw / length
    return state
end

-- The place at a time according to what is known now.
local function guess(track, now)
    local history, out = track.history, track.shown
    local last = history[#history]
    ffi.copy(out, last.state, SIZE)
    if now >= last.time then
        local before = history[#history - 1]
        if before and (last.jumped or last.time - before.time > 200) then before = nil end
        local seconds = math.min((now - last.time) / 1000, LONGEST_GUESS)
        motion.extrapolate(out, before and before.state, last.state, before and (last.time - before.time) / 1000, seconds)
        return
    end
    for i = #history, 2, -1 do
        local a, b = history[i - 1], history[i]
        if now >= a.time then
            if b.jumped then
                ffi.copy(out, a.state, SIZE)
            else
                motion.interpolate(out, a.state, b.state, (now - a.time) / (b.time - a.time), (b.time - a.time) / 1000)
            end
            return
        end
    end
    ffi.copy(out, history[1].state, SIZE)
end

local function add_error(track, now)
    local out, wrong = track.shown, track.error
    local part = math.exp(-SMOOTHING * math.max(now - track.error_time, 0) / 1000)
    out.x, out.y, out.z = out.x + wrong[1] * part, out.y + wrong[2] * part, out.z + wrong[3] * part
end

function race:on_state(slot, time, body)
    local track, now = self.tracks[slot], self.client:now()
    if not track or slot == self.local_slot or not now or time > now + 1000 then return end
    local state = parse(body)
    local history = track.history
    local last = history[#history]
    if not state or last and time <= last.time then return end

    local jumped = last ~= nil and motion.is_jump(last.state, state, (time - last.time) / 1000, self.length)
    local x, y, z
    if last then
        guess(track, now)
        add_error(track, now)
        x, y, z = track.shown.x, track.shown.y, track.shown.z
    end
    history[#history + 1] = {time = time, state = state, jumped = jumped}
    if #history > HISTORY then table.remove(history, 1) end
    -- The kart stays where the player sees it, and moves to the better place bit by bit.
    track.error, track.error_time = {0, 0, 0}, now
    if last and not jumped then
        guess(track, now)
        local shown = track.shown
        local wrong = {x - shown.x, y - shown.y, z - shown.z}
        if math.sqrt(wrong[1] ^ 2 + wrong[2] ^ 2 + wrong[3] ^ 2) < self.length * JUMP then track.error = wrong end
    end
end

-- Where the kart of another player is now, or nil if there is no news of it yet.
function race:state(slot)
    local track, now = self.tracks[slot], self.client:now()
    if not track or #track.history == 0 or not now then return end
    guess(track, now)
    add_error(track, now)
    return track.shown
end

-- How far a kart is, for the standings.
function race:progress(slot)
    local history = self.tracks[slot].history
    if slot == self.local_slot then return self.own_progress or 0 end
    return #history > 0 and history[#history].state.progress or 0
end

return race

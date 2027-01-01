-- The connection to the server of internal/multiplayer: messages over TCP, and states and the clock over UDP. If the
-- network blocks UDP, everything goes over TCP. protocol.go describes the format.

local ffi = require "ffi"
local json = require "lib.json"

local VERSION = 1
local STATE, PING = "\1", "\2"
local PING_RATE, PING_RATE_START, KEEP_ALIVE = 1, 0.1, 10 -- seconds
local UDP_TIMEOUT, SERVER_TIMEOUT = 4, 40
local CLOCK_SAMPLES = 15

local client = {}
client.__index = client

local number_buffer = ffi.new("double[1]")
local function pack_double(value)
    number_buffer[0] = value
    return ffi.string(number_buffer, 8)
end
-- Returns nil for infinity and for what is not a number. LuaJIT keeps its own values in the bits of a NaN, so reading one
-- from the network could crash the game.
local function unpack_double(bytes, at)
    ffi.copy(number_buffer, bytes:sub(at, at + 7), 8)
    if bit.band(ffi.cast("const uint32_t *", number_buffer)[1], 0x7FF00000) == 0x7FF00000 then return end
    return number_buffer[0]
end
local function pack_short(value) return string.char(value % 256, math.floor(value / 256)) end

-- on_message(message) and on_state(race number, slot, time, body) get what the server sends.
function client.new(hello, on_message, on_state)
    hello.t, hello.version = "hello", VERSION
    return setmetatable({hello = hello, on_message = on_message, on_state = on_state, samples = {}, incoming = "",
                         status = "connecting"}, client)
end

function client:connect(host, port)
    self.port = port
    self.tcp = restomod.connect("tcp", host, port)
end

function client:fail(problem)
    self.status, self.problem = "closed", problem
    self.tcp:close()
    if self.udp then self.udp:close() end
end

function client:send_frame(payload) self.tcp:send(pack_short(#payload) .. payload) end

function client:say(message)
    if self.status ~= "closed" then self:send_frame(json.encode(message)) end
end

function client:has_udp() return self.udp_seen and restomod.time() - self.udp_seen < UDP_TIMEOUT end

-- Milliseconds of the server's clock, or nil if it is not known yet.
function client:now()
    if self.offset then return restomod.time() * 1000 + self.offset end
end

-- The time that a packet needs to the server and back, in milliseconds.
function client:ping() return self.round_trip end

function client:send_state(race, body)
    if not self.token or not self.offset then return end
    local packet = STATE .. self.token .. pack_short(race) .. pack_double(self:now()) .. body
    if self:has_udp() then self.udp:send(packet) else self:send_frame(packet) end
end

local function on_pong(self, packet)
    if #packet ~= 17 then return end
    local received = restomod.time() * 1000
    local sent, server_time = unpack_double(packet, 2), unpack_double(packet, 10)
    if not sent or not server_time then return end
    -- The fastest packet of the last ones says the most about the clock.
    local samples = self.samples
    samples[#samples + 1] = {trip = received - sent, offset = server_time - (sent + received) / 2}
    if #samples > CLOCK_SAMPLES then table.remove(samples, 1) end
    local best = samples[1]
    for _, sample in ipairs(samples) do
        if sample.trip < best.trip then best = sample end
    end
    self.offset, self.round_trip = best.offset, best.trip
end

local function on_packet(self, packet)
    local kind = packet:sub(1, 1)
    if kind == PING then
        on_pong(self, packet)
    elseif kind == STATE and #packet > 12 then
        local low, high, slot = packet:byte(2, 4)
        local time = unpack_double(packet, 5)
        if time then self.on_state(low + high * 256, slot, time, packet:sub(13)) end
    end
end

local function on_frame(self, payload)
    if payload:sub(1, 1) ~= "{" then return on_packet(self, payload) end
    local ok, message = pcall(json.decode, payload)
    if not ok or type(message) ~= "table" then return self:fail("The server sent something strange.") end
    if message.t == "welcome" then
        self.token = message.token:gsub("%x%x", function(hex) return string.char(tonumber(hex, 16)) end)
        self.id, self.game = message.id, message.game
        self.status = "open"
        self.udp = restomod.connect("udp", self.tcp:address(), self.port)
    end
    self.on_message(message)
end

local function send_pings(self, now)
    if not self.token or now < (self.next_ping or 0) then return end
    self.next_ping = now + (#self.samples < CLOCK_SAMPLES and PING_RATE_START or PING_RATE)
    local packet = PING .. self.token .. pack_double(now * 1000)
    self.udp:send(packet)
    if not self:has_udp() or now >= (self.next_keep_alive or 0) then
        self.next_keep_alive = now + KEEP_ALIVE
        self:send_frame(packet)
    end
end

-- Receives everything that arrived. Has to run in every frame.
function client:poll()
    if self.status == "closed" then return end
    local now = restomod.time()
    -- A game that loads a track does not come here for a long time, and that is not the server's fault.
    if not self.heard or now - self.polled > 1 then self.heard = now end
    self.polled = now

    local status, problem = self.tcp:status()
    if status == "closed" then return self:fail(problem) end
    if status == "connecting" then return end
    if not self.greeted then
        self.greeted = true
        self:say(self.hello)
    end

    while self.status ~= "closed" do
        local bytes = self.tcp:receive()
        if not bytes then break end
        self.heard, self.incoming = now, self.incoming .. bytes
        while self.status ~= "closed" and #self.incoming >= 2 do
            local low, high = self.incoming:byte(1, 2)
            local size = low + high * 256
            if #self.incoming < 2 + size then break end
            local payload = self.incoming:sub(3, 2 + size)
            self.incoming = self.incoming:sub(3 + size)
            on_frame(self, payload)
        end
    end
    while self.status ~= "closed" and self.udp do
        local packet = self.udp:receive()
        if not packet then break end
        self.udp_seen = now
        on_packet(self, packet)
    end
    if self.status == "closed" then return end
    if now - self.heard > SERVER_TIMEOUT then return self:fail("The server does not answer.") end
    send_pings(self, now)
end

function client:close()
    if self.status ~= "closed" then self:fail() end
end

return client

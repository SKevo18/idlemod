-- Test only: runs Lua code from harness.py inside the game. The code can wait for frames, press keys, use the mouse,
-- take pictures and search the memory. The game makes no sound.
local ffi = require "ffi"
local C, winmm = ffi.C, nil

ffi.cdef [[
typedef struct { uint32_t type; int32_t dx, dy; uint32_t data, flags, time; uintptr_t extra; } remote_mouse;
typedef struct { uint32_t type; uint16_t key, scan; uint32_t flags, time; uintptr_t extra; uint32_t _[2]; } remote_key;
typedef struct { uint8_t *base, *allocation; uint32_t allocation_protect, size, state, protect, type; } remote_region;
unsigned __stdcall SendInput(unsigned, void *, int);
unsigned __stdcall MapVirtualKeyW(unsigned, unsigned);
int __stdcall GetSystemMetrics(int);
size_t __stdcall VirtualQuery(const void *, remote_region *, size_t);
int __stdcall VirtualProtect(void *, size_t, uint32_t, uint32_t *);
long __stdcall CoInitialize(void *);
long __stdcall CoCreateInstance(const void *, void *, uint32_t, const void *, void **);
void *__stdcall VirtualAlloc(void *, size_t, uint32_t, uint32_t);
void *__stdcall GetForegroundWindow(void);
void *__stdcall GetCurrentProcess(void);
int __stdcall TerminateProcess(void *, unsigned);
uint32_t __stdcall GetCurrentThreadId(void);
void *__stdcall GetThreadDesktop(uint32_t);
int __stdcall SwitchDesktop(void *);
]]

local folder = ... .. "\\..\\..\\..\\build\\test\\sessions\\" .. assert(os.getenv("RESTOMOD_REMOTE")) .. "\\"

-- Everything that makes a sound on current versions of Windows ends in IAudioRenderClient::ReleaseBuffer, which has a
-- flag for silence. This sets the flag in every call.
local function mute()
    local ole32 = ffi.load("ole32")
    local function guid(a, b, c, ...)
        local bytes = ffi.new("uint8_t[16]")
        ffi.cast("uint32_t *", bytes)[0] = a
        ffi.cast("uint16_t *", bytes)[2], ffi.cast("uint16_t *", bytes)[3] = b, c
        for i, byte in ipairs {...} do bytes[7 + i] = byte end
        return bytes
    end
    local out = ffi.new("void *[1]")
    local function call(object, index, ctype, ...)
        local method = ffi.cast("long (__stdcall *)(void *" .. ctype .. ")", ffi.cast("void ***", object)[0][index])
        local result = method(object, ...)
        if result < 0 then error(("sound method %d: 0x%08X"):format(index, result % 2 ^ 32)) end
        return out[0]
    end
    ole32.CoInitialize(nil)
    local enumerator = guid(0xBCDE0395, 0xE52F, 0x467C, 0x8E, 0x3D, 0xC4, 0x57, 0x92, 0x91, 0x69, 0x2E)
    local interface = guid(0xA95664D2, 0x9614, 0x4F35, 0xA7, 0x46, 0xDE, 0x8D, 0xB6, 0x36, 0x17, 0xE6)
    if ole32.CoCreateInstance(enumerator, nil, 1, interface, out) < 0 then return end
    local device = call(out[0], 4, ", int, int, void **", 0, 0, out)
    local client = guid(0x1CB9AD4C, 0xDBFA, 0x4C32, 0xB1, 0x78, 0xC2, 0xF5, 0x68, 0xA7, 0x03, 0xB2)
    local audio = call(device, 3, ", void *, uint32_t, void *, void **", client, 1, nil, out)
    local format = call(audio, 8, ", void **", out)
    call(audio, 3, ", int, uint32_t, int64_t, int64_t, void *, void *", 0, 0, 1000000, 0, format, nil)
    local render = guid(0xF294ACFC, 0x3146, 0x4483, 0xA7, 0xBF, 0xAD, 0xDC, 0xA7, 0xC2, 0x60, 0xE2)
    local renderer = call(audio, 14, ", void *, void **", render, out)
    local slot = ffi.cast("uint32_t **", renderer)[0] + 4
    local code = ffi.cast("uint8_t *", C.VirtualAlloc(nil, 4096, 0x3000, 0x40))
    -- mov dword [esp+0Ch], 2; jmp original
    ffi.copy(code, "\xC7\x44\x24\x0C\x02\x00\x00\x00\xE9", 9)
    ffi.cast("int32_t *", code + 9)[0] = ffi.cast("int32_t", slot[0]) - ffi.cast("int32_t", code + 13)
    local old = ffi.new("uint32_t[1]")
    C.VirtualProtect(slot, 4, 0x40, old)
    slot[0] = ffi.cast("uint32_t", code)
end
local muted, message = pcall(mute)
if not muted then restomod.log("cannot mute the game: %s", message) end

local remote = setmetatable({ffi = ffi}, {__index = _G})
local lines

function remote.print(...)
    local parts = {}
    for i = 1, select("#", ...) do parts[i] = tostring((select(i, ...))) end
    lines[#lines + 1] = table.concat(parts, "\t")
end

function remote.stop() C.TerminateProcess(C.GetCurrentProcess(), 0) end

function remote.wait(frames) for _ = 1, frames or 1 do coroutine.yield() end end

-- Only one desktop at a time gets input, and every game that runs in a test has its own.
local function send(input)
    C.SwitchDesktop(C.GetThreadDesktop(C.GetCurrentThreadId()))
    if C.SendInput(1, input, ffi.sizeof("remote_mouse")) == 0 then error("Windows does not take the input") end
end

local function send_key(key, up)
    local extended = (key >= 0x21 and key <= 0x2E) and 1 or 0
    local scan = key == 0xC0 and 0x29 or C.MapVirtualKeyW(key, 0) -- the console key is a place and not a letter
    send(ffi.new("remote_key", {1, key, scan, extended + (up and 2 or 0)}))
end

-- Holds a key, given as a letter or a virtual key code, for some frames.
function remote.key(key, frames)
    key = type(key) == "string" and key:upper():byte() or key
    send_key(key)
    remote.wait(frames or 4)
    send_key(key, true)
    remote.wait(2)
end
function remote.key_down(key) send_key(type(key) == "string" and key:upper():byte() or key) end
function remote.key_up(key) send_key(type(key) == "string" and key:upper():byte() or key, true) end

function remote.console() remote.key(0xC0) end
function remote.type(text) for c in text:gmatch(".") do remote.key(c == " " and 0x20 or c == "_" and 0xBD or c, 2) end end

-- Moves the mouse to a point of the screen. All games start with the mouse in the middle.
function remote.move(x, y)
    local width, height = C.GetSystemMetrics(0), C.GetSystemMetrics(1)
    send(ffi.new("remote_mouse", {0, math.ceil(x * 65536 / width), math.ceil(y * 65536 / height), 0, 0x8001}))
    remote.wait(2)
end
function remote.nudge(dx, dy) send(ffi.new("remote_mouse", {0, dx, dy, 0, 1})) remote.wait(1) end
function remote.button(down, right) send(ffi.new("remote_mouse", {0, 0, 0, 0, (right and 8 or 2) * (down and 1 or 2)})) end
function remote.click(x, y, right)
    if x then remote.move(x, y) end
    remote.button(true, right)
    remote.wait(4)
    remote.button(false, right)
    remote.wait(2)
end

function remote.shot(name)
    restomod.screenshot(folder .. (name or "shot") .. ".bmp")
    remote.wait(2)
end

-- Searches the writable memory for values. scan("int32_t", 7) starts, and scan.again(8) keeps the places that are 8
-- now. scan.again also takes a function (new, old), for example to find what became smaller.
local found, found_type, found_values
local function regions()
    local list, at, region = {}, 0x10000, ffi.new("remote_region")
    while at < 0x7FFF0000 and C.VirtualQuery(ffi.cast("void *", at), region, ffi.sizeof(region)) ~= 0 do
        local base = tonumber(ffi.cast("uintptr_t", region.base))
        if region.state == 0x1000 and (region.protect == 4 or region.protect == 8 or region.protect == 0x40)
           and region.type ~= 0x40000 and region.size <= 0x8000000 then list[#list + 1] = {base, region.size} end
        at = base + region.size
    end
    return list
end
local function collect(pointer, count, wanted, base, size, tolerance)
    for i = 0, count - 1 do
        local value = pointer[i]
        if value >= wanted - tolerance and value <= wanted + tolerance then
            found[#found + 1] = base + i * size
            found_values[#found_values + 1] = tonumber(value)
        end
    end
end
remote.scan = setmetatable({}, {__call = function(_, ctype, wanted, low, high)
    found, found_type, found_values = {}, ctype, {}
    local size = ffi.sizeof(ctype)
    local tolerance = (ctype == "float" or ctype == "double") and math.max(math.abs(wanted), 1) * 1e-4 or 0
    local pointer_type = ffi.typeof("$ *", ffi.typeof(ctype))
    jit.on() -- nothing calls back into Lua here
    for _, region in ipairs(regions()) do
        if region[1] >= (low or 0) and region[1] < (high or 0x7FFFFFFF) then
            collect(ffi.cast(pointer_type, region[1]), math.floor(region[2] / size), wanted, region[1], size, tolerance)
        end
    end
    jit.off()
    return #found
end})
function remote.scan.again(wanted)
    local keep, values = {}, {}
    local test = type(wanted) == "function" and wanted or function(new) return math.abs(new - wanted) < 1e-3 end
    for i, address in ipairs(found) do
        local region = ffi.new("remote_region")
        C.VirtualQuery(ffi.cast("void *", address), region, ffi.sizeof(region))
        if region.state == 0x1000 and region.protect ~= 1 then
            local new = tonumber(ffi.cast(ffi.typeof("$ *", ffi.typeof(found_type)), address)[0])
            if test(new, found_values[i]) then keep[#keep + 1], values[#values + 1] = address, new end
        end
    end
    found, found_values = keep, values
    return #found
end
function remote.scan.list(count)
    for i = 1, math.min(count or 20, #found) do remote.print(("0x%X = %s"):format(found[i], found_values[i])) end
end

-- Values at an address: peek("int32_t", 0x5E8520, 4) and poke("float", address, 2.5)
function remote.peek(ctype, address, count)
    local pointer, values = ffi.cast(ffi.typeof("$ *", ffi.typeof(ctype)), address), {}
    for i = 0, (count or 1) - 1 do values[i + 1] = tonumber(pointer[i]) end
    return unpack(values)
end
function remote.poke(ctype, address, value) ffi.cast(ffi.typeof("$ *", ffi.typeof(ctype)), address)[0] = value end

local job, id
restomod.on_frame(function()
    if not job then
        local file = io.open(folder .. "in.lua", "rb")
        if not file then return end
        local code = file:read("*a")
        file:close()
        os.remove(folder .. "in.lua")
        lines, id = {}, code:match("^%-%- (%d+)\n")
        local chunk, failure = loadstring(code, "=code")
        if chunk then setfenv(chunk, remote) else chunk = function() error(failure, 0) end end
        job = coroutine.create(chunk)
    end
    local results = {coroutine.resume(job)}
    if coroutine.status(job) ~= "dead" then return end
    if results[1] then
        if #results > 1 then remote.print(unpack(results, 2)) end
    else
        lines[#lines + 1] = "error: " .. debug.traceback(job, tostring(results[2]))
    end
    job = nil
    local file = assert(io.open(folder .. "out.new", "wb"))
    file:write(table.concat(lines, "\n"))
    file:close()
    os.rename(folder .. "out.new", folder .. "out." .. id)
end)

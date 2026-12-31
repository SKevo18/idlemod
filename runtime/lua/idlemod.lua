-- The game-independent part of the mod API. runtime.c runs this file once, before the game's first instruction,
-- with a table of C functions (log, hook, unhook, write, time, and the ones of overlay.h and net.h) and facts (base,
-- sha256, lua_dir, data_dir, mods).

local core = ...
local ffi = require "ffi"

-- Hooks are FFI callbacks, and LuaJIT cannot enter a callback from a compiled FFI call.
jit.off()

-- A hook runs on the coroutine that used the FFI last. If that one waits, the hook would damage its stack, and it could
-- not go on. So each use of the FFI after a coroutine stopped makes the current one the last again.
local some_type = ffi.typeof("int")
local resume = coroutine.resume
local function back(...)
    ffi.sizeof(some_type)
    return ...
end
function coroutine.resume(...) return back(resume(...)) end

local function results(ok, ...)
    if not ok then error(..., 0) end
    return ...
end
function coroutine.wrap(f)
    local thread = coroutine.create(f)
    return function(...) return results(coroutine.resume(thread, ...)) end
end

package.path = core.lua_dir .. "?.lua"

idlemod = {}

function idlemod.log(format, ...)
    core.log(select("#", ...) > 0 and format:format(...) or format)
end

local function to_bytes(hex)
    return (hex:gsub("%s+", ""):gsub("%x%x", function(b) return string.char(tonumber(b, 16)) end))
end

local function to_hex(bytes)
    return (bytes:gsub(".", function(c) return ("%02X "):format(c:byte()) end):sub(1, -2))
end

-- Undo functions of the mod that is loading, so that a mod that fails leaves nothing behind.
local undo = {}

local function check_bytes(address, hex, what)
    local want = to_bytes(hex)
    local have = ffi.string(ffi.cast("const char *", address), #want)
    if have ~= want then
        error(("%s at 0x%X: expected %s, found %s"):format(what, address, to_hex(want), to_hex(have)), 3)
    end
    return want
end

-- Replaces code or constants. `old` is what must be there now; anything else is an error.
function idlemod.patch(address, old, new)
    local before, after = check_bytes(address, old, "patch"), to_bytes(new)
    if #before ~= #after then error(("patch at 0x%X: old and new differ in length"):format(address), 2) end
    if not core.write(address, after) then error(("patch at 0x%X: cannot write"):format(address), 2) end
    undo[#undo + 1] = function() core.write(address, before) end
end

-- Several patches as one switch: returns a function that puts them in with true and takes them out with false. All of
-- them are checked now, so a wrong one fails before the game runs.
function idlemod.patches(list)
    local checked, on = {}, false
    for i, patch in ipairs(list) do
        local before, after = check_bytes(patch[1], patch[2], "patch"), to_bytes(patch[3])
        if #before ~= #after then error(("patch at 0x%X: old and new differ in length"):format(patch[1]), 2) end
        checked[i] = {patch[1], before, after}
    end
    local function set(state)
        if state == on then return end
        on = state
        for _, patch in ipairs(checked) do core.write(patch[1], patch[state and 3 or 2]) end
    end
    undo[#undo + 1] = function() set(false) end
    return set
end

-- Follows pointers of the game: takes the one at `address`, adds the next offset, and so on. Returns a pointer to a
-- value of the C type, or nil if one of the pointers is null.
function idlemod.follow(ctype, address, ...)
    local at = ffi.cast("uint8_t *", address)
    for i = 1, select("#", ...) do
        at = ffi.cast("uint8_t **", at)[0]
        if at == nil then return nil end
        at = at + select(i, ...)
    end
    return ffi.cast(ffi.typeof("$ *", ffi.typeof(ctype)), at)
end

-- Replaces a function of the game. `symbol` is {address, C type, first bytes}, and `replacement` gets the original
-- function and then the game's arguments. If it fails, the call goes to the original and the error is logged once.
-- Several scripts can hook the same function. The last one runs first, and its original is the one before it.
local hooks = {}

local function start_hook(symbol)
    local address, ctype = symbol[1], ffi.typeof(symbol[2])
    check_bytes(address, symbol[3], "hook")
    local chain = {}
    local callback = ffi.cast(ctype, function(...) return chain.first.run(...) end)
    local trampoline, message = core.hook(address, tonumber(ffi.cast("uintptr_t", callback)))
    if not trampoline then
        callback:free()
        error(("hook at 0x%X: %s"):format(address, message), 3)
    end
    chain.first = {run = ffi.cast(ctype, trampoline)}
    hooks[address] = chain
    return chain
end

function idlemod.hook(symbol, replacement)
    local address = symbol[1]
    local chain = hooks[address] or start_hook(symbol)
    local link, broken = {next = chain.first}, false
    local function original(...) return link.next.run(...) end
    function link.run(...)
        if not broken then
            local ok, result = pcall(replacement, original, ...)
            if ok then return result end
            broken = true
            idlemod.log("error in the hook at 0x%X, it is off now: %s", address, tostring(result))
        end
        return original(...)
    end
    chain.first = link
    -- A module that is loaded in between can have a later hook, which stays.
    undo[#undo + 1] = function()
        local before = chain.first
        if before == link then
            chain.first = link.next
        else
            while before.next ~= link do before = before.next end
            before.next = link.next
        end
        if not chain.first.next then
            core.unhook(address)
            hooks[address] = nil
        end
    end
end

-- A function of the game that mods can call. If a script hooks it, the call goes to the hook.
function idlemod.func(symbol)
    if not hooks[symbol[1]] then check_bytes(symbol[1], symbol[3], "function") end -- a hook has checked them already
    return ffi.cast(symbol[2], symbol[1])
end

-- A list of handlers. A handler that fails is logged and removed; the others keep running.
function idlemod.event()
    local handlers = {}
    local event = {}
    function event.add(handler)
        handlers[#handlers + 1] = handler
        undo[#undo + 1] = function()
            for i, h in ipairs(handlers) do
                if h == handler then return table.remove(handlers, i) end
            end
        end
    end
    -- Calls every handler; each result that is not nil replaces the last argument for the next one.
    function event.fire(subject, value)
        local i = 1
        while handlers[i] do
            local ok, result = pcall(handlers[i], subject, value)
            if ok then
                if result ~= nil then value = result end
                i = i + 1
            else
                idlemod.log("error in a handler, it is off now: %s", tostring(result))
                table.remove(handlers, i)
            end
        end
        return value
    end
    return event
end

-- The overlay starts with the first script that needs it, because it hooks the graphics and the keyboard.
local CONSOLE_KEY = 0xC0
local frame = idlemod.event()
local overlay_runs = false
local focused, key_handlers = nil, {}

-- Every key goes to the console if it is open, then to the script that has the focus, then to the handlers of the key.
local function on_input(event, value)
    if idlemod.menu.is_open() or (event == "key" and value == CONSOLE_KEY) then
        idlemod.menu.event(event, value)
    else
        if focused then
            local ok, message = pcall(focused, event, value)
            if not ok then
                idlemod.log("error in the handler of focus, it is off now: %s", message)
                focused = nil
            end
        elseif event == "key" and key_handlers[value] then
            key_handlers[value].fire(event, value)
        end
    end
    core.capture(idlemod.menu.is_open() or focused ~= nil)
end

local requests = {}

local function finish_requests()
    for i = #requests, 1, -1 do
        local request = requests[i]
        local status, answer = request.core:result()
        if status or answer then
            table.remove(requests, i)
            local ok, message = pcall(request.handler, status, answer)
            if not ok then idlemod.log("error in the handler of a request: %s", message) end
        end
    end
end

local function start_overlay()
    if overlay_runs then return end
    overlay_runs = true
    core.overlay(function(event, value)
        if event == "check" then return idlemod.menu.check() end
        if event ~= "frame" then return on_input(event, value) end
        finish_requests()
        frame.fire()
        idlemod.menu.frame()
    end)
end

-- on_frame(function() ... end) runs before the game shows a picture.
function idlemod.on_frame(handler)
    frame.add(handler)
    start_overlay()
end

-- on_key(key, function() ... end) runs a function when the user presses a key, given as a virtual key code. The game
-- and other scripts with a function for the key get it too.
function idlemod.on_key(key, handler)
    key_handlers[key] = key_handlers[key] or idlemod.event()
    key_handlers[key].add(handler)
    core.watch(key)
    start_overlay()
end

-- Takes the keyboard away from the game until focus(nil). The handler gets "key" with a virtual key code, and "char" with
-- the text that a key types.
function idlemod.focus(handler)
    if handler == focused then return end
    focused = handler
    core.capture(idlemod.menu.is_open() or focused ~= nil)
    start_overlay()
end

-- Draw on the next picture, from on_frame or from a hook that runs while the game draws. Colors are 0xAARRGGBB.
idlemod.draw = {
    rectangle = core.rectangle, -- x, y, width, height, color, color at the bottom
    text = core.text,           -- x, y, text, size in pixels, bold, color; returns the width
    text_width = core.text_width, -- text, size, bold
}

-- Width and height of the picture. Both are 0 before the first one.
function idlemod.screen()
    local width, height = core.screen()
    return width, height
end

-- The view and the projection of the last scene, for games that give them to Direct3D. Each is a const float * to 16
-- floats, as in D3DMATRIX. Returns nil if there was no scene yet.
function idlemod.transforms()
    local view, projection = core.transforms()
    if view then return ffi.cast("const float *", view), ffi.cast("const float *", projection) end
end

-- Seconds since some moment, for measuring.
idlemod.time = core.time

-- connect("tcp" or "udp", host, port) returns a connection at once, without waiting for the server:
--   connection:status()   "connecting", "open", or "closed" and the reason
--   connection:send(bytes), connection:receive() -> bytes or nil, for UDP one packet
--   connection:address()  the IP address of the server
--   connection:close()
idlemod.connect = core.connect

-- http("GET" or "POST", url, body, handler) asks a web server and goes on at once. In a later frame handler(status, body)
-- gets the answer, or handler(nil, problem) runs if there is none. The body can be nil.
function idlemod.http(method, url, body, handler)
    requests[#requests + 1] = {core = core.request(method, url, body), handler = handler}
    start_overlay()
end

-- save(name, table) keeps a table of texts, numbers and lists between the starts of a game. All games share the names.
-- load(name) returns the table, or an empty one.
local json = require "json"
local function data_path(name)
    if not name:find("^[%w_]+$") then error(("bad name %q for saved data"):format(name), 3) end
    return core.data_dir .. name .. ".json"
end
function idlemod.save(name, value)
    local file = assert(io.open(data_path(name), "wb"))
    file:write(json.encode(value))
    file:close()
end
function idlemod.load(name)
    local file = io.open(data_path(name), "rb")
    if not file then return {} end
    local ok, value = pcall(json.decode, file:read("*a"))
    file:close()
    return ok and type(value) == "table" and value or {}
end

-- Saves the next picture, with the menu if it is open, as a BMP file.
idlemod.screenshot = core.screenshot

idlemod.menu = assert(loadfile(core.lua_dir .. "menu.lua"))(core, function(take_back) undo[#undo + 1] = take_back end,
                                                            function() return idlemod.game.name end)
idlemod.menu.start = start_overlay

-- Runs a function that loads something. If it fails, everything it did is taken back.
local function undoable(load, ...)
    local outer = undo
    undo = {}
    local ok, result = xpcall(load, debug.traceback, ...)
    if not ok then
        for i = #undo, 1, -1 do undo[i]() end
    end
    undo = outer
    return ok, result
end

local function load_undoable(name, load)
    local ok, message = undoable(load)
    if not ok then idlemod.log("error: %s not loaded: %s", name, message) end
    return ok
end

-- Several mods can use the same module. It keeps its hooks even if the mod that needed it first fails later.
local load_module = require
function require(name)
    local ok, result = undoable(load_module, name)
    if not ok then
        package.loaded[name] = nil -- the next mod that needs it gets the same error
        error(result, 0)
    end
    return result
end

-- Addresses only hold for one exact exe, so an unknown one runs without any scripts.
local module = require("games.index")[core.sha256]
if not module then
    idlemod.log("error: no scripts for this exe (sha256 %s)", core.sha256)
    return
end
-- Windows can load an exe with the flag DYNAMIC_BASE anywhere. The module of such a game uses idlemod.base.
local header = core.base + ffi.cast("int32_t *", core.base + 0x3C)[0]
local movable = bit.band(ffi.cast("uint16_t *", header + 0x5E)[0], 0x40) ~= 0
idlemod.base = core.base
if core.base ~= 0x400000 and not movable then
    idlemod.log("error: no scripts, because the exe is loaded at 0x%X", core.base)
    return
end
if not load_undoable("game " .. module, function() idlemod.game = require("games." .. module) end) then return end
idlemod.log("game: %s", idlemod.game.name)

for folder in core.mods:gmatch("[^;]+") do
    if load_undoable("mod " .. folder, function() assert(loadfile(folder .. "\\init.lua"))(folder) end) then
        idlemod.log("mod loaded: %s", folder)
    end
end

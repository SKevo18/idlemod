-- The game-independent part of the mod API. runtime.c runs this file once, before the game's first instruction,
-- with a table of C functions (log, hook, unhook, write) and facts (base, sha256, lua_dir, mods).

local core = ...
local ffi = require "ffi"

-- Hooks are FFI callbacks, and LuaJIT cannot enter a callback from a compiled FFI call.
jit.off()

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

-- Replaces a function of the game. `symbol` is {address, C type, first bytes}; `replacement` gets the original
-- function and then the game's arguments. If it fails, the call goes to the original and the error is logged once.
function idlemod.hook(symbol, replacement)
    local address, ctype = symbol[1], ffi.typeof(symbol[2])
    check_bytes(address, symbol[3], "hook")

    local original, broken
    local callback = ffi.cast(ctype, function(...)
        if not broken then
            local ok, result = pcall(replacement, original, ...)
            if ok then return result end
            broken = true
            idlemod.log("error in the hook at 0x%X, it is off now: %s", address, tostring(result))
        end
        return original(...)
    end)
    local trampoline, message = core.hook(address, tonumber(ffi.cast("uintptr_t", callback)))
    if not trampoline then
        callback:free()
        error(("hook at 0x%X: %s"):format(address, message), 2)
    end
    original = ffi.cast(ctype, trampoline)
    undo[#undo + 1] = function() core.unhook(address) end
end

-- A function of the game that mods can call.
function idlemod.func(symbol)
    check_bytes(symbol[1], symbol[3], "function")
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

-- Runs a file; if it fails, takes back everything it did.
local function load_undoable(name, load)
    undo = {}
    local ok, message = xpcall(load, debug.traceback)
    if not ok then
        for i = #undo, 1, -1 do undo[i]() end
        idlemod.log("error: %s not loaded: %s", name, message)
    end
    return ok
end

-- Addresses only hold for one exact exe, so an unknown one runs without any scripts.
local module = require("games.index")[core.sha256]
if not module then
    idlemod.log("error: no scripts for this exe (sha256 %s)", core.sha256)
    return
end
if core.base ~= 0x400000 then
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

-- Replaces functions of the game. A symbol is {address, C type, first bytes}.

local ffi = require "ffi"
local bytes = require "restomod.bytes"
local core = require "restomod.core"
local undo = require "restomod.undo"

local hooks = {}

-- By address. Several scripts can hook the same function, and the last one runs first.
local chains = {}

local function start(symbol)
    local address, ctype = symbol[1], ffi.typeof(symbol[2])
    bytes.check(address, symbol[3], "hook")
    local chain = {}
    local callback = ffi.cast(ctype, function(...) return chain.first.run(...) end)
    local trampoline, message = core.hook(address, tonumber(ffi.cast("uintptr_t", callback)))
    if not trampoline then
        callback:free()
        error(("hook at 0x%X: %s"):format(address, message), 3)
    end
    chain.first = {run = ffi.cast(ctype, trampoline)}
    chains[address] = chain
    return chain
end

-- `replacement` gets the original function and then the arguments of the game. The original of a script is the hook before
-- it, if there is one. If the replacement fails, the call goes to the original, and the error is logged once.
function hooks.hook(symbol, replacement)
    local address = symbol[1]
    local chain = chains[address] or start(symbol)
    local link, broken = {next = chain.first}, false
    local function original(...) return link.next.run(...) end
    function link.run(...)
        if not broken then
            local ok, result = pcall(replacement, original, ...)
            if ok then return result end
            broken = true
            restomod.log("error in the hook at 0x%X, it is off now: %s", address, tostring(result))
        end
        return original(...)
    end
    chain.first = link
    -- A module that is loaded in between can have a later hook, which stays.
    undo.add(function()
        local before = chain.first
        if before == link then
            chain.first = link.next
        else
            while before.next ~= link do before = before.next end
            before.next = link.next
        end
        if not chain.first.next then
            core.unhook(address)
            chains[address] = nil
        end
    end)
end

-- A function of the game that mods can call. If a script hooks it, the call goes to the hook.
function hooks.func(symbol)
    if not chains[symbol[1]] then bytes.check(symbol[1], symbol[3], "function") end -- a hook has checked them already
    return ffi.cast(symbol[2], symbol[1])
end

return hooks

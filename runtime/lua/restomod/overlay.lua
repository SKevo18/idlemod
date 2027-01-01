-- Calls the other parts of the API for each picture of the game and for each key. It starts with the first script that
-- needs it, because it hooks the graphics and the keyboard.

local core = require "restomod.core"

local overlay = {}

local listeners = {check = {}, frame = {}, key = {}, char = {}}
local runs = false

-- The kinds are "frame", "key" with a virtual key code, "char" with the text that a key types, and "check" in test/check.c.
function overlay.listen(kind, listener) table.insert(listeners[kind], listener) end

function overlay.start()
    if runs then return end
    runs = true
    core.overlay(function(kind, value)
        for _, listener in ipairs(listeners[kind]) do listener(value) end
    end)
end

return overlay

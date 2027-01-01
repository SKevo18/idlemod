-- The keyboard. Every key goes to the console if it is open, then to the script that has the focus, then to the handlers
-- of the key.

local console = require "restomod.console"
local core = require "restomod.core"
local new_event = require "restomod.event"
local overlay = require "restomod.overlay"

local keyboard = {}

local focused
local handlers = {} -- by virtual key code

local function update_capture() core.capture(console.is_open() or focused ~= nil) end

local function handle(kind, value)
    if console.is_open() or (kind == "key" and value == console.KEY) then
        console.event(kind, value)
    elseif focused then
        local ok, message = pcall(focused, kind, value)
        if not ok then
            restomod.log("error in the handler of focus, it is off now: %s", message)
            focused = nil
        end
    elseif kind == "key" and handlers[value] then
        handlers[value].fire(kind, value)
    end
    update_capture()
end
overlay.listen("key", function(key) handle("key", key) end)
overlay.listen("char", function(text) handle("char", text) end)

-- on_key(key, function() ... end) runs a function when the user presses a key, given as a virtual key code. The game
-- and other scripts with a function for the key get it too.
function keyboard.on_key(key, handler)
    handlers[key] = handlers[key] or new_event()
    handlers[key].add(handler)
    core.watch(key)
    overlay.start()
end

-- Takes the keyboard away from the game until focus(nil). The handler gets "key" with a virtual key code, and "char" with
-- the text that a key types.
function keyboard.focus(handler)
    if handler == focused then return end
    focused = handler
    update_capture()
    overlay.start()
end

return keyboard

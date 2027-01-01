-- Makes a list of handlers. A handler that fails is logged and removed, and the others keep running.

local undo = require "restomod.undo"

return function()
    local handlers = {}
    local event = {}
    function event.add(handler)
        handlers[#handlers + 1] = handler
        undo.add(function()
            for i, h in ipairs(handlers) do
                if h == handler then return table.remove(handlers, i) end
            end
        end)
    end
    -- Calls every handler. Each result that is not nil replaces the last argument for the next one.
    function event.fire(subject, value)
        local i = 1
        while handlers[i] do
            local ok, result = pcall(handlers[i], subject, value)
            if ok then
                if result ~= nil then value = result end
                i = i + 1
            else
                restomod.log("error in a handler, it is off now: %s", tostring(result))
                table.remove(handlers, i)
            end
        end
        return value
    end
    return event
end

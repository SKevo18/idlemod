-- Takes back what a mod has done, so that a mod that fails while it loads leaves nothing behind.

local undo = {}

local steps = {} -- of what is loading now

-- Remembers a function that takes back what has just happened.
function undo.add(step) steps[#steps + 1] = step end

-- Runs a function that loads something, and returns whether it worked and its result or the error. If it fails,
-- everything it did is taken back.
function undo.run(load, ...)
    local outer = steps
    steps = {}
    local ok, result = xpcall(load, debug.traceback, ...)
    if not ok then
        for i = #steps, 1, -1 do steps[i]() end
    end
    steps = outer
    return ok, result
end

return undo

-- A hook runs on the coroutine that used the FFI last. If that one waits, the hook would damage its stack, and it could
-- not go on. So each use of the FFI after a coroutine stopped makes the current one the last again.

local ffi = require "ffi"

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

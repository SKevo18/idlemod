-- Helpers for numbers and pointers.

local ffi = require "ffi"

local values = {}

function values.clamp(value, low, high) return math.max(low, math.min(high, value)) end

-- The address of a pointer as a number, which can be the key of a table.
function values.address(pointer) return tonumber(ffi.cast("uintptr_t", pointer)) end

-- A number with four bytes, or the address of a pointer, as it is in machine code. So a patch can make the game read a
-- value of a script.
function values.to_code(value) return bit.tohex(bit.bswap(values.address(value))) end

-- Reads a float that comes from somebody else. Returns nil if it is no finite number. This looks at the bits first,
-- because LuaJIT keeps its own values in a NaN, and reading one could crash the game.
function values.finite(pointer)
    if bit.band(ffi.cast("const uint32_t *", pointer)[0], 0x7F800000) == 0x7F800000 then return end
    return ffi.cast("const float *", pointer)[0]
end

return values

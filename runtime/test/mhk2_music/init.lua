-- Test only: changes the music of Moorhuhn Kart 2 a hundred times, each time while the timer thread refills it.
-- That is the moment in which the game can crash without mods/mhk_2/music_crash_fix.
local ffi = require "ffi"
local mhk2 = idlemod.game

ffi.cdef [[
void *__stdcall GetCurrentProcess(void);
int __stdcall TerminateProcess(void *, unsigned);
unsigned long __stdcall GetTickCount(void);
]]
local change_music = idlemod.func {0x420780, "void (__cdecl *)(void)", "A1 7C 85 5E 00 85 C0 74 0D"}
local music = ffi.cast("uint8_t **", 0x5E857C)

local changes, during_refill, frames = 0, 0, 0
mhk2.on_frame(function()
    frames = frames + 1
    if frames < 100 or music[0] == nil then return end

    local refilling = ffi.cast("volatile long *", music[0] + 0x58)
    local start = ffi.C.GetTickCount()
    while refilling[0] == 0 and ffi.C.GetTickCount() - start < 300 do end
    if refilling[0] ~= 0 then during_refill = during_refill + 1 end

    changes = changes + 1
    if changes % 10 == 1 then idlemod.log("change %d, %d of them during a refill", changes, during_refill) end
    change_music()
    if changes == 100 then
        idlemod.log("done, %d changes, %d of them during a refill", changes, during_refill)
        ffi.C.TerminateProcess(ffi.C.GetCurrentProcess(), 0)
    end
end)

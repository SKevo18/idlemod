-- Moorhuhn Kart 2 sometimes crashes when a race starts. A timer thread refills the music every 100 ms, and the game
-- frees the music without waiting for a refill that is running. This mod stops the timer first and then waits.
-- mhk2-experiments (MIT License, Copyright (c) 2026 Markimk13) found the cause and fixes it the same way in the exe.
local ffi = require "ffi"

ffi.cdef [[
#pragma pack(push, 1)
typedef struct { uint8_t _0[0x58]; long refilling; unsigned timer; uint8_t has_timer; } mhk2_music;
#pragma pack(pop)
unsigned __stdcall timeKillEvent(unsigned);
unsigned __stdcall timeEndPeriod(unsigned);
long __stdcall InterlockedExchange(long *, long);
void __stdcall Sleep(unsigned long);
]]
local winmm = ffi.load("winmm")
local free_music = {0x488FD0, "void (__thiscall *)(void *)", "56 68 18 FE 59 00 8B F1"}

restomod.hook(free_music, function(original, this)
    local music = ffi.cast("mhk2_music *", this)
    if music.has_timer ~= 0 then
        winmm.timeKillEvent(music.timer)
        winmm.timeEndPeriod(100)
        music.has_timer = 0
    end
    -- The flag stays set, so a refill that is only about to begin gives up by itself.
    local lock = ffi.cast("long *", ffi.cast("uint8_t *", this) + ffi.offsetof("mhk2_music", "refilling"))
    local waited = 0
    while ffi.C.InterlockedExchange(lock, 1) ~= 0 and waited < 2000 do
        ffi.C.Sleep(1)
        waited = waited + 1
    end
    if waited > 0 then restomod.log("waited for a music refill (%d x 1 ms), this could have been a crash", waited) end
    original(this)
end)

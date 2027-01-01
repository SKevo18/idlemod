-- Some races do not start with Space, because their clock or the keyboard is in a wrong state.
local ffi = require "ffi"
local mhk3, menu = restomod.game, restomod.menu

ffi.cdef [[
int16_t __stdcall GetAsyncKeyState(int);
void *__stdcall GetForegroundWindow(void);
]]
local user32 = ffi.load("user32")

-- A new clock only gets its frequency and speed. The rest is what the memory held before, also the time, which the race
-- reads before the clock runs. This clears all 38h bytes first.
restomod.patch(0x4EC770,
    "56 57 8B F1 8D 7E 18 57 FF 15 34 F3 53 00 85 C0 75 09 C7 07 E8 03 00 00 89 47 04 0F 57 C0 F3 0F 11 46 30 " ..
    "F3 0F 10 05 00 41 55 00 5F C6 06 00 F3 0F 11 46 34 8B C6 5E C3",
    "56 57 8B F1 8B F9 33 C0 6A 0E 59 F3 AB 8D 7E 18 57 FF 15 34 F3 53 00 85 C0 75 06 C7 07 E8 03 00 00 " ..
    "C7 46 34 00 00 80 3F 8B C6 5F 5E C3 90 90 90 90 90 90 90 90 90 90 90")

-- The end of a pause starts a clock again, even if it never ran. Now it leaves such a clock alone. The room comes from
-- a replacement for QueryPerformanceCounter, which never fails.
restomod.patch(0x4EC826,
    "80 3E 00 75 3A 8D 44 24 04 50 FF 15 38 F3 53 00 85 C0 75 0A FF 15 24 F5 53 00 33 C9 EB 08 " ..
    "8B 4C 24 08 8B 44 24 04 " ..
    "2B 46 10 1B 4E 14 8B 56 08 03 D0 8B 46 0C 13 C1 89 56 08 89 46 0C C6 06 01 5E 83 C4 08 C3",
    "80 3E 00 75 32 83 7E 08 00 74 2C 8D 44 24 04 50 FF 15 38 F3 53 00 8B 4C 24 08 8B 44 24 04 " ..
    "2B 46 10 1B 4E 14 8B 56 08 03 D0 8B 46 0C 13 C1 89 56 08 89 46 0C C6 06 01 5E 83 C4 08 C3 " ..
    "90 90 90 90 90 90 90 90")

-- DirectInput has room for 16 events of the mouse and gives back 1 if there were more. The game takes that for an
-- error, and after an error of the mouse it does not read the keyboard.
restomod.patch(0x42B5F1, "3B C7 74 33", "85 C0 7D 33")
restomod.patch(0x42B606, "0F 85 AD 02 00 00", "0F 85 DB 00 00 00")
restomod.patch(0x42B623, "E9 91 02 00 00", "E9 BF 00 00 00")
restomod.patch(0x42B70C, "3B C7 74 2F", "85 C0 7D 2F")

local WAITING = -1
local NETWORK = 2
local KEYS = {0x20, 0x0D} -- Space and Enter
local input = ffi.cast("uint8_t **", 0x578454)
local window = ffi.cast("void **", 0x578458)
local SPACE = 0x59 -- in the input, the start looks only at this key

restomod.on_frame(function()
    local race = mhk3.last_race[0]
    if race == nil or race.start_state ~= WAITING or race.is_over ~= 0 or race.is_paused ~= 0 then return end
    if race.settings.connection == NETWORK or menu.is_open() then return end
    if user32.GetForegroundWindow() ~= window[0] then return end
    for _, key in ipairs(KEYS) do
        if user32.GetAsyncKeyState(key) < 0 then input[0][SPACE] = 1 end
    end
end)

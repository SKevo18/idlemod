-- Test only: Moorhuhn Kart 2 in a silent 640x480 window that does not take the focus.
-- The patches come from mhk2-experiments (sandbox/tools/prep_fps.py, prep_opt.py), see lua/games/mhk2.lua.
local patch = idlemod.patch

patch(0x46F8B4, "C6 40 0C 01", "C6 40 0C 00")                   -- a framed window instead of fullscreen
patch(0x46F94A, "6A 20", "6A 0B")                               -- its size
patch(0x46F94E, "6A 21", "6A 0C")
patch(0x4030A5, "89 46 08 89 46 0C", "89 5E 08 89 5E 0C")       -- default volume 0
patch(0x4030C9, "C7 46 18 01 00 00 00", "C7 46 18 00 00 00 00") -- default resolution 640x480
patch(0x403652, "74 76", "EB 76")                               -- no pause without the focus
patch(0x4728F2, "C6 05 94 4F 5C 00 00", "C6 05 94 4F 5C 00 01") -- full speed without the focus
patch(0x407081, "0F 8B 17 07 00 00", "90 90 90 90 90 90")       -- no camera flight before the race
patch(0x46F91D, "6A 05", "6A 04")                               -- show without activating
patch(0x46F975, "6A 02", "6A 12")
patch(0x53302A, "6A 06", "6A 16")
patch(0x533DEA, "6A 06", "6A 16")
patch(0x533E85, "6A 26", "6A 36")
patch(0x534B50, "6A 06", "6A 16")
patch(0x53140E, "6A 09", "6A 04")
patch(0x57D3F6, "53 8B 5C 24 08", "33 C0 C2 08 00")             -- no invisible developer dialogs
patch(0x46F3AC, "E8 9F 55 03 00", "83 C4 04 90 90")             -- several games may run at once
patch(0x46F3B3, "0F 85 C8 00 00 00", "90 E9 C8 00 00 00")

-- Functions of Moorhuhn Kart Thunder, as address, C type and first bytes.

return {
    -- profiles, driver, profile. The driver 0 is the player, and the profile -1 is the current one.
    get_money = {0x4C11D0, "int (__thiscall *)(void *, int, int)", "8B 44 24 08 83 F8 FF 75 02 8B 01 8B 54 24 04"},
    -- profiles, driver, money, profile
    set_money = {0x4C1200, "void (__thiscall *)(void *, int, int, int)",
                 "8B 44 24 0C 83 F8 FF 75 02 8B 01 8B 54 24 08"},
    -- The game calls these for every contact of a kart with a face of colreset.lwo or colmesh.lwo. They fill a joint
    -- for the physics and return it: joint settings, joint, contact
    touch_reset_zone = {0x4BEDE0, "void *(__thiscall *)(void *, void *, mhk4_contact *)",
                        "81 EC 90 00 00 00 56 57 8D 4C 24 08"},
    touch_wall = {0x4BE660, "void *(__thiscall *)(void *, void *, mhk4_contact *)",
                  "81 EC 28 01 00 00 53 55 56 8B E9 57"},

    -- The race itself, once per picture: race, input
    update_race = {0x489140, "void (__thiscall *)(mhk4_race *, void *)", "83 EC 0C 53 55 56 57 8B F1"},
    delete_race = {0x4885D0, "void (__thiscall *)(mhk4_race *)", "6A FF 68 E5 0E 52 00 64 A1"},
    -- Runs when all karts are through the finish line, writes the records and opens the window with the results.
    show_results = {0x488250, "uint8_t (__thiscall *)(mhk4_race *)", "64 A1 00 00 00 00 6A FF 68 1C 0E 52 00"},
    -- The part of it that sorts the karts and writes highscores and the career
    record_results = {0x487CC0, "void (__thiscall *)(mhk4_race *)", "6A FF 64 A1 00 00 00 00 68 A6 0D 52 00"},
    -- Puts everything on its place for the start, after the track is loaded and when the player starts again
    start_race = {0x488AF0, "void (__thiscall *)(mhk4_race *)", "55 8B EC 83 E4 F8 6A FF 68 FA 0E 52 00"},
    -- race, 0 to hide the boxes with items and take them out of the physics, or 1 to put them back
    show_boxes = {0x487BC0, "void (__thiscall *)(mhk4_race *, int)", "53 8A 5C 24 08 56 57 8B F1 33 FF"},
    update_ranks = {0x484D20, "void (__thiscall *)(mhk4_race *)", "83 EC 58 53 55 8B E9"},
    -- kart, race time, laps. Returns 1 if the kart is through the finish line, also on all later calls.
    check_finish = {0x496600, "uint8_t (__thiscall *)(mhk4_kart *, float, int)", "83 EC 0C 56 8B F1 8A 86 20 06 00 00"},
    -- One step of the physics for a kart of the game's LAN mode, which has no motor and no driver. It puts the kart
    -- where x, forward and side say: kart, time, length of the step
    update_remote_kart = {0x49E110, "void (__thiscall *)(mhk4_kart *, float, float)",
                          "83 EC 58 53 8B D9 F3 0F 10 4B 78"},
    -- Loads a kart with its driver: kart, renderer, scene, number, entry of config.xml, controls, controls of the
    -- computer for the time after the finish, upgrades, and what they do
    create_kart = {
        0x499290,
        "mhk4_kart *(__thiscall *)(mhk4_kart *, void *, void *, int, void *, void *, void *, void *, void *)",
        "6A FF 68 1B 26 52 00 64 A1",
    },
    use_item = {0x497250, "void (__thiscall *)(mhk4_kart *)", "55 8B EC 83 E4 F8 81 EC 50 08 00 00"},
    -- What an item does to the kart that it hits: kart, item, number of the attacker, 1 for quad damage, 1 to tell it
    -- the others in the LAN mode, where this does nothing to a kart of another computer
    hit_kart = {0x4969B0, "void (__thiscall *)(mhk4_kart *, int, int, int, int)",
                "55 8B EC 83 E4 F8 81 EC 04 05 00 00"},
    -- Makes a rocket, an oil spill and so on: list, item, position, direction, number of the owner
    add_projectile = {0x4829D0, "void (__thiscall *)(void *, int, const float *, const float *, int)",
                      "6A FF 64 A1 00 00 00 00 68 73 0D 52 00"},
    -- Like touch_wall, for a kart and something that add_projectile made
    touch_projectile = {0x4BEB60, "void *(__thiscall *)(void *, void *, mhk4_contact *)",
                        "81 EC 90 00 00 00 53 56 8B D9 57"},
    -- kart, animation, speed, seconds to fade in, seconds to fade out, seconds between them, 1 to start at its first
    -- picture, 1 to tell it the others in the LAN mode, 1 to hide the other animations
    play_animation = {0x495F60, "void (__thiscall *)(mhk4_kart *, int, float, float, float, float, int, int, int)",
                      "8A 44 24 20 84 C0 53 8B 5C 24 08"},
    -- kart, animation, seconds to fade out or -1, 1 to tell it the others
    stop_animation = {0x495A10, "void (__thiscall *)(mhk4_kart *, int, float, int)",
                      "56 57 8B 7C 24 0C 8D 04 7F 8B F1"},
    -- Takes a dead kart out of the arena: kart, 0
    remove_kart = {0x495DF0, "void (__thiscall *)(mhk4_kart *, int)", "8A 44 24 04 53 56 33 F6 84 C0"},
    -- How far a point is around the track, from 0 to 255: map, x y z
    track_position = {0x4C0F80, "uint8_t (__thiscall *)(void *, const float *)", "8B C1 8B 48 10 F3 0F 10 50 04"},
    -- The text in the middle before the start: HUD, 0 for "press a key" or 1 for "wait for the others", player
    set_start_text = {0x4929B0, "void (__thiscall *)(void *, int, int)", "8B 44 24 04 85 C0 56 8B F1 75 25"},
    -- The window procedure. After the window was minimized the game waits until it comes back.
    window_procedure = {0x49E760, "long (__stdcall *)(void *, unsigned, unsigned, long)",
                        "8B 54 24 08 83 FA 0F 56 8B 74 24 10"},
    -- program, number of the sound, or 0xFFFF for items without one, where the XACT of Wine crashes
    play_sound = {0x464C80, "void *(__thiscall *)(mhk4_program *, int)", "51 8B 91 64 05 00 00 33 C0 85 D2"},
    -- HUD, number of the kart, x y z. Moves the point on the small map and shows it.
    move_map_point = {0x492850, "void (__thiscall *)(mhk4_hud *, int, const float *)",
                      "64 A1 00 00 00 00 6A FF 68 CF 1A 52 00"},
    -- The page with the buttons "Mehrspieler", "Highscores" and so on. The first function makes its windows, and the
    -- second one shows it.
    create_main_page = {0x4AECA0, "void (__thiscall *)(mhk4_menu *)", "55 8B EC 83 E4 F8 6A FF 68 B9 37 52 00"},
    show_main_page = {0x4A8A40, "void (__thiscall *)(mhk4_menu *)", "56 57 8B F1 33 FF 57 8B CE E8 F2 E7 FF FF"},
    -- The page "Einzelrennen", which shows a kart in front of the window. Showing it chooses the first track, class and
    -- laps again, and the functions for the next ones are what its arrows call with an event that they do not look at.
    create_single_page = {0x4B0250, "void (__thiscall *)(mhk4_menu *)", "55 8B EC 83 E4 F8 6A FF 68 A9 3A 52 00"},
    show_single_page = {0x4A9110, "void (__thiscall *)(mhk4_menu *)", "6A FF 68 A0 2E 52 00 64 A1"},
    hide_single_page = {0x4A0F20, "void (__thiscall *)(mhk4_menu *)", "83 EC 08 56 8B 41 60 0F 57 C0"},
    next_track = {0x4A9730, "uint8_t (__thiscall *)(mhk4_menu *, const void *)",
                  "64 A1 00 00 00 00 6A FF 68 CD 2E 52 00"},
    next_class = {0x4A4E90, "uint8_t (__thiscall *)(mhk4_menu *, const void *)", "56 8B F1 8B 86 9C 01 00 00"},
    next_laps = {0x4A4FA0, "uint8_t (__thiscall *)(mhk4_menu *, const void *)", "56 8B F1 8B 86 98 01 00 00 83 E8 03"},
    -- The page with the best times of single races: menu, 1 if its button for going back leads to the main page
    create_highscores_page = {0x4B41A0, "void (__thiscall *)(mhk4_menu *)", "55 8B EC 83 E4 F8 6A FF 68 7F 44 52 00"},
    show_highscores_page = {0x4A6470, "void (__thiscall *)(mhk4_menu *, int)", "53 55 56 8B F1 57 33 ED 33 DB"},
    -- The whole menu, once per picture. Returns what the program has to do next.
    update_menu = {0x4A4300, "int (__thiscall *)(mhk4_menu *)", "53 56 8B F1 8B 86 A0 00 00 00 85 C0"},
    delete_menu = {0x4AE240, "void (__thiscall *)(mhk4_menu *)", "6A FF 68 B9 35 52 00 64 A1"},
    -- What each kart has of its own, after the scene with the rest of all karts: kart, time, step, camera
    draw_kart = {0x495060, "void (__thiscall *)(mhk4_kart *, float, float, void *)",
                 "56 8B F1 8B 86 80 06 00 00 85 C0 75 6A"},
    -- The last part of the scene of a race, after it come the HUD and the other windows: list, time, step, camera
    draw_projectiles = {0x482690, "void (__thiscall *)(void *, float, float, void *)",
                        "55 8B EC 83 E4 F8 83 EC 1C 53 8B D9"},
    new = {0x50B1AE, "void *(__cdecl *)(size_t)", "6A 01 FF 74 24 08 E8 73 3E 00 00"},
    -- string, text, length
    set_string = {0x401900, "void *(__thiscall *)(mhk4_string *, const char *, size_t)", "53 8B D9 8B 53 18 83 FA 10"},
}

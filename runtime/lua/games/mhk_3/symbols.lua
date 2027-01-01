-- The functions of Moorhuhn Kart 3 that mods call or hook. The comments name the arguments and say what it does.

return {
    -- kart, item: puts an item into the slot of a kart
    set_item = {0x4F7020, "void (__thiscall *)(void *, int)", "8B 44 24 04 39 81 90 05 00 00 74 16"},
    -- kart, time, seconds: uses the item in the slot
    use_item = {0x4FCBE0, "void (__thiscall *)(mhk3_kart *, float, float)", "0F 57 C0 81 EC C4 00 00 00 53 55 56"},

    -- scene, device, file, layer: puts another copy of a loaded model into the scene
    add_object = {0x40F6B0, "mhk3_object *(__thiscall *)(void *, void *, const char *, uint32_t)",
                  "6A FF 68 03 DA 53 00 64 A1 00 00 00 00"},
    move_object = {0x405330, "void (__thiscall *)(mhk3_object *, const mhk3_vector *)",
                   "55 8B EC 83 E4 F8 83 EC 68 56"},
    turn_object = {0x4056F0, "void (__thiscall *)(mhk3_object *, const mhk3_vector *, int)",
                   "55 8B EC 83 E4 F8 83 EC 60 8A 45 0C"},
    scale_object = {0x405830, "void (__thiscall *)(mhk3_object *, const mhk3_vector *)", "8B 44 24 04 8B 10 89 51 44"},
    -- direction: the angle around the y axis
    angle_of = {0x4F6D10, "double (__stdcall *)(const mhk3_vector *)", "56 8B 74 24 08 D9 46 04 D8 06"},
    -- map, position: the section of the track
    section_at = {0x4E9340, "uint8_t (__thiscall *)(void *, const mhk3_vector *)", "F3 0F 10 41 04 F3 0F 5C 01"},

    -- Fills the minimap and the rest of the display, once for each picture. Dots 0 to 5 are the karts, 6 to 17
    -- are blue.
    update_minimap = {0x4A4960, "void (__thiscall *)(mhk3_race *)", "83 EC 28 53 56 8B F1 83 BE 90 00 00 00 FF"},
    -- race: gives each kart and driver the light of the place where the kart is
    light_karts = {0x4A7300, "void (__thiscall *)(mhk3_race *)", "83 EC 1C 53 57 8B F9 8B 47 70 33 DB 85 C0"},
    show_dot = {0x4D6260, "void (__thiscall *)(void *, int)", "53 8B D9 8B 43 14 8B 48 74 57 33 FF"},
    hide_dot = {0x4D62A0, "void (__thiscall *)(void *, int)", "53 8B D9 8B 43 14 8B 48 74 57 33 FF"},
    move_dot = {0x4D6130, "void (__thiscall *)(void *, int, float, float)", "64 A1 00 00 00 00 6A FF 68 B9 5F 53 00"},

    -- hud: the text that says which key starts the race
    hide_start_text = {0x4D7130, "void (__thiscall *)(void *)", "55 8B E9 8B 45 14 8B 48 74 57 33 FF 85 C9 7E 2D"},

    -- race, sounds, device, settings: loads the track and the karts
    load_race = {0x4AAE90, "bool (__thiscall *)(mhk3_race *, void *, void *, mhk3_settings *)",
                 "6A FF 68 7C 20 53 00 64 A1 00 00 00 00"},
    -- race, input: runs the race up to now and shows a picture
    run_race = {0x4A8020, "bool (__thiscall *)(mhk3_race *, uint8_t *)", "55 8B EC 83 E4 F8 81 EC 6C 02 00 00"},
    unload_race = {0x4AE3F0, "bool (__thiscall *)(mhk3_race *)", "56 8B F1 E8 38 59 FF FF 8B 0D"},
    -- menu: shows a picture
    run_menu = {0x4C88C0, "bool (__thiscall *)(mhk3_menu *)", "55 8B EC 83 E4 F8 6A FF 68 70 4A 53 00"},
    -- menu, page: leaves the page that is open and enters another one
    change_page = {0x4C74A0, "void (__thiscall *)(mhk3_menu *, mhk3_page *)",
                   "56 8B F1 8B 4E 64 85 C9 74 05 8B 01 FF 50 0C"},
    click_sound = {0x4C74C0, "void (__thiscall *)(mhk3_menu *)", "56 8B F1 8B 4E 60 8B 56 40 F3 0F 2A 82 08 0A 00 00"},
    -- memory of the game: size in bytes
    new = {0x50A690, "void *(__cdecl *)(uint32_t)", "56 8B 74 24 08 EB 10 56 E8 87 4E 00 00"},
    subscriber_methods = 0x543608, -- of an object that CEGUI calls after a click in the main menu

    -- Counts laps and finds out who is through the finish.
    count_laps = {0x4A6480, "void (__thiscall *)(mhk3_race *)", "55 8B EC 83 E4 F8 6A FF 68 1C 1E 53 00"},
    -- kart, time, seconds: one step of the physics, 100 for each second
    move_kart = {0x4FF1A0, "void (__thiscall *)(mhk3_kart *, double, double)",
                 "55 8B EC 83 E4 F8 6A FF 68 CB A8 53 00"},
    -- race scene, time, camera: draws the world
    draw_scene = {0x40E870, "void (__thiscall *)(void *, double, void *)", "55 8B EC 83 E4 F8 6A FF 68 18 DA 53 00"},
    -- hud, event: the player has typed a name for the high scores
    save_highscore = {0x4DD8A0, "bool (__thiscall *)(mhk3_hud *, const void *)",
                      "53 8B 1D C4 F0 53 00 55 56 8B F1 33 C0 57"},
    resume_clock = {0x4EC820, "void (__thiscall *)(mhk3_clock *)", "83 EC 08 56 8B F1 80 3E 00"},
    -- race, off
    mute_race = {0x4A5330, "void (__thiscall *)(mhk3_race *, bool)", "8A 44 24 04 53 56 8B F1 84 C0"},
    -- What a stamper and moving walls do to a kart
    press_kart = {0x4FD870, "void (__thiscall *)(mhk3_kart *)", "83 EC 18 55 56 8B F1 F3 0F 10 86 BC 28 00 00"},
    crush_kart = {0x4FEF10, "void (__thiscall *)(mhk3_kart *)", "83 EC 18 55 56 8B F1 F3 0F 10 86 C0 28 00 00"},
    -- kart, position: an explosion, which also removes the rocket, froster and shrinker of the kart
    explode = {0x4FD9C0, "void (__thiscall *)(mhk3_kart *, const mhk3_vector *)",
               "83 EC 18 53 55 56 8B F1 8B 86 2C 27 00 00"},
    add_normal = {0x4D56A0, "void (__thiscall *)(mhk3_normals *, const mhk3_vector *)",
                  "56 8B F1 8B 46 10 8B 4E 08 40 3B C8"},
    -- animation, strength from 0 to 1; animation, time of its start
    set_animation = {0x4A72B0, "void (__thiscall *)(void *, float)",
                     "53 8B 5C 24 08 56 57 8B F9 33 F6 EB 03 8D 49 00"},
    start_animation = {0x4A7260, "void (__thiscall *)(void *, float)",
                       "53 8B 5C 24 08 56 57 8B F9 33 F6 EB 03 8D 49 00"},

    -- What happens at a contact with a wall, a reset zone or a fall zone: self, result, contact. Gives back the result.
    touch_wall = {0x4D4880, "mhk3_surface *(__thiscall *)(void *, mhk3_surface *, mhk3_contact *)",
                  "81 EC AC 00 00 00 53 56 8B B4 24 BC"},
    touch_reset = {0x4D5410, "mhk3_surface *(__thiscall *)(void *, mhk3_surface *, mhk3_contact *)",
                   "81 EC 90 00 00 00 53 8B 9C 24 9C"},
    touch_fall = {0x4D58A0, "mhk3_surface *(__thiscall *)(void *, mhk3_surface *, mhk3_contact *)",
                  "81 EC AC 00 00 00 55 56 8B B4 24 BC"},
}

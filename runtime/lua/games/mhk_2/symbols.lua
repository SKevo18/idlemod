-- Functions of Moorhuhn Kart 2, as address, C type and first bytes. The comments name the parameters first.
-- Addresses and field offsets come from https://github.com/Markimk13/mhk2-experiments
-- (MIT License, Copyright (c) 2026 Markimk13).

return {
    -- car, item
    activate_powerup = {0x42D320, "void (__thiscall *)(void *, int)", "56 57 8B F1 E8 87 FB FF FF"},
    -- menu. Starts the race that the game parameters describe
    start_race = {0x4122E0, "int (__thiscall *)(void *)", "6A FF 68 BF 6F 58 00"},
    -- vehicle, seconds. Adds the forces of the engine, the wheels and the air for one step of the physics
    drive = {0x43F700, "void (__cdecl *)(mhk2_vehicle *, float)", "81 EC D0 00 00 00 53"},
    -- physics, pairs of bodies that are close, how many, room for the contacts, how many fit. Returns the contacts
    -- found
    find_contacts = {0x4DC870, "unsigned (__cdecl *)(void *, void *, unsigned, mhk2_contact *, unsigned)",
                     "83 EC 54 8B 4C 24 60"},
    -- physics. Writes down for each vehicle which meshes it touches
    note_contacts = {0x43F2D0, "void *(__cdecl *)(void *)", "83 EC 40 53 57 8B 7C 24 4C"},
    -- car. Ends the siren, shield or turbo that is running
    end_powerup = {0x42CEB0, "void (__thiscall *)(void *)", "56 8B F1 8B 86 74 02 00 00"},
    -- race. Loads the track and the karts
    load_race = {0x408540, "int (__thiscall *)(mhk2_race *)", "6A FF 68 7E 65 58 00"},
    -- race. Frees the race and writes settings.dat
    exit_race = {0x4038D0, "int (__thiscall *)(mhk2_race *)", "56 57 68 F4 5D 59 00"},
    -- race, seconds. Everything that a race does in a frame, except for the drawing
    update_race = {0x4067B0, "bool (__thiscall *)(mhk2_race *, float)", "6A FF 68 B8 5F 58 00"},
    -- race. Puts all karts back on the grid, after the loading and for "repeat the race"
    reset_race = {0x4061E0, "void (__thiscall *)(mhk2_race *)", "6A FF 64 A1 00 00 00 00"},
    -- race, name. Opens the pause menu when the window loses the focus
    race_event = {0x4035C0, "void (__thiscall *)(mhk2_race *, const char *, int, int)", "6A FF 68 D0 5D 58 00"},
    -- physics, seconds
    update_physics = {0x469060, "void (__thiscall *)(void *, float)", "D9 44 24 04 57 8B F9"},
    -- car, seconds
    update_car = {0x4318F0, "void (__thiscall *)(mhk2_car *, float)", "6A FF 68 BA 91 58 00"},
    -- car
    draw_car = {0x42E4C0, "void (__thiscall *)(mhk2_car *)", "51 55 56 8B F1 8B 06 57"},
    -- car + 0x2C, message, text. A hit, the start line, or a place on the track. Returns 1 if a shield took the hit.
    car_message = {0x4305F0, "float (__thiscall *)(uint8_t *, int, const char *)", "6A FF 68 E8 90 58 00"},
    -- controller, seconds. The thinking of a computer kart
    update_computer = {0x43A4E0, "void (__thiscall *)(mhk2_controller *, float)", "83 EC 78 53 56 8B F1"},
    -- car manager + 4, message, number of the car. A kart takes an item box
    take_box = {0x437BE0, "int (__thiscall *)(void *, int, int)", "6A FF 68 D8 97 58 00"},
    -- car manager, car. How far a kart is in front of the player, for the speed of the computer karts
    lead = {0x437830, "float (__thiscall *)(void *, mhk2_car *)", "51 56 8B F1 8B 4E 1C"},
    -- car manager. Makes up times for all karts that are not through when the player is
    estimate_times = {0x437920, "void (__thiscall *)(void *)", "83 EC 10 53 55 56 57 8B E9"},
    -- input, name of an action. 0 if it is not used
    read_input = {0x45C890, "float (__thiscall *)(void *, const char *)", "51 53 55 56 57 8B F9"},
    -- returns the object that reads the keyboard and the mouse
    input = {0x4016A0, "void *(__cdecl *)(void)", "6A FF 68 EB 5C 58 00"},
    -- texts, result, number, line
    get_text = {0x490C70, "mhk2_string *(__thiscall *)(void *, mhk2_string *, int, int)", "51 56 8B F1 8D 44 24 10"},
    -- messages, name. Returns the number of a message
    message_id = {0x465380, "int (__thiscall *)(void *, const char *)", "6A FF 68 50 C4 58 00"},
    -- vehicle, 0. Moves the body of a vehicle to its matrix
    move_body = {0x4D3510, "void (__cdecl *)(mhk2_vehicle *, int)", "8B 54 24 04 8B 42 24"},
    -- frame. Tells the graphics that a frame has moved
    update_frame = {0x53B220, "void *(__cdecl *)(mhk2_frame *)", "8B 44 24 04 33 C9"},
    -- menu, page. Fills the menu with the items of a page
    set_page = {0x413DD0, "void (__thiscall *)(mhk2_menu *, int)", "6A FF 68 82 71 58 00"},
    -- menu, seconds. The input for the page that is shown
    update_menu = {0x414930, "int (__thiscall *)(mhk2_menu *, float)", "6A FF 68 F6 71 58 00"},
    -- menu, seconds. Moves the selection with up, down and the mouse
    navigate = {0x4117D0, "void (__thiscall *)(mhk2_menu *, float)", "6A FF 68 50 6F 58 00"},
    -- menu, number of the kart. Puts the time and the name that the player typed into the high scores of time trials
    add_high_score = {0x412AE0, "void (__thiscall *)(mhk2_menu *, int)", "83 EC 14 53 55 56 57"},
    -- menu. Draws the items of the page
    draw_items = {0x412620, "void (__thiscall *)(mhk2_menu *)", "6A FF 68 E0 6F 58 00"},
    -- menu + 0x130
    clear_items = {0x4077E0, "void (__thiscall *)(void *)", "53 8B D9 56 8B 73 04"},
    -- menu, text, y. Returns a new button in the middle
    add_button = {0x413C00, "mhk2_item *(__thiscall *)(mhk2_menu *, const char *, int)", "6A FF 68 D0 70 58 00"},
    -- picture, place, part of the picture, color, 1
    draw_picture = {0x47BB50, "void (__cdecl *)(void *, const float *, const float *, float, float, float, float, int)",
                    "6A FF 68 FB DA 58 00"},
    -- hud. Draws the numbers over the race for one player
    draw_hud = {0x418ED0, "void (__thiscall *)(mhk2_hud *)", "6A FF 68 04 78 58 00"},
    -- returns the object that draws all texts
    text_drawer = {0x4014E0, "mhk2_drawer *(__cdecl *)(void)", "6A FF 68 EB 5C 58 00"},
    -- drawer. Save and restore the style
    save_style = {0x48E570, "void (__thiscall *)(mhk2_drawer *)", "8D 41 04 50 83 C1 24"},
    restore_style = {0x48CCF0, "void (__thiscall *)(mhk2_drawer *)", "53 8B D9 56 8B 73 2C"},
    -- drawer, name of a font
    set_font = {0x48E760, "void (__thiscall *)(mhk2_drawer *, const char *)", "6A FF 68 58 EC 58 00"},
    -- drawer, text, x, y
    draw_text = {0x490820, "void (__thiscall *)(mhk2_drawer *, const char *, float, float)", "6A FF 68 08 EF 58 00"},
    -- drawer, result, text. Returns the result with x, y, width and height
    measure_text = {0x4908F0, "float *(__thiscall *)(mhk2_drawer *, float *, const char *)", "6A FF 68 30 EF 58 00"},
    -- text, other text. Copies the other text
    set_text = {0x4954D0, "void (__thiscall *)(mhk2_string *, const mhk2_string *)", "8B 44 24 04 6A FF 6A 00 50"},
    -- returns the object that plays all sounds
    sounds = {0x401390, "void *(__cdecl *)(void)", "6A FF 68 EB 5C 58 00"},
    -- sounds, name, 1. Returns a sound or null
    find_sound = {0x488CA0, "void ***(__thiscall *)(void *, const char *, int)", "6A FF 68 30 E8 58 00"},
    -- "phantom record" or "phantom replay". Returns what writes down the drive of a time trial, or what plays it, or
    -- null
    recorder = {0x43B980, "mhk2_recorder *(__cdecl *)(const char *)", "6A FF 68 28 9A 58 00"},
    -- keyboard, word. Whether the player has typed the word. Only a race asks, for its cheat "lap".
    has_typed = {0x45F350, "bool (__thiscall *)(void *, const char *)", "8B 44 24 04 53 56 57 8D 70 01"},
}

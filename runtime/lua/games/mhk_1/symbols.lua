-- Where the functions and variables are in MHKE-XXL.exe. The comment of a function has its arguments.
return {
    application = 0x68F938,
    menu = 0x68FCE4,
    track_class = 0x589F44,
    item_order = 0x68EC84,
    -- name, text
    make_name = {0x401610, "void *(__thiscall *)(void *, const char *)", "8A 44 24 04 53 55 8B E9"},
    -- kart, name. Returns the item, or nil if the kart cannot take it now.
    pick_up = {0x414AD0, "void *(__thiscall *)(void *, void *)", "6A FF 68 C0 7D 57 00"},
    functions = {
        -- application, variable, text
        set_variable = {0x44ADC0, "void (__thiscall *)(mhk_application *, const char *, const mhk_name *)",
                        "6A FF 68 F0 B5 57 00"},
        -- application, variable. Returns the text.
        get_variable = {0x44ABA0, "mhk_string *(__thiscall *)(mhk_application *, const char *)",
                        "6A FF 68 A8 B5 57 00"},
        -- application, true = stop the clock of the game, which counts how often that was asked for
        pause = {0x44CBA0, "void (__thiscall *)(mhk_application *, char)", "8A 44 24 04 33 D2 3A C2"},

        -- track. Runs once per picture, and deletes the track when it is over.
        update_track = {0x482840, "void (__thiscall *)(mhk_track *)", "6A FF 68 12 0A 58 00"},
        -- track, state
        set_track_state = {0x47F9E0, "void (__thiscall *)(mhk_track *, int)", "6A FF 68 22 05 58 00"},
        -- track, a command such as "menu:start:main"
        command = {0x4815D0, "void (__thiscall *)(mhk_track *, const mhk_name *)", "6A FF 68 6A 07 58 00"},
        -- track, driver, "Player" or "Opponent", position, rotation
        create_kart = {0x47F200, "mhk_kart *(__thiscall *)(mhk_track *, const mhk_name *, const mhk_string *, int, " ..
                       "float, float, float, int, float)",
                       "6A FF 68 6F 03 58 00"},
        -- track, name. Returns an object of the level.
        find_object = {0x4594F0, "mhk_kart *(__thiscall *)(mhk_track *, const mhk_name *)", "6A FF 68 F8 C4 57 00"},
        -- track, object. Takes it out of the level but does not delete it.
        remove_object = {0x459460, "void (__thiscall *)(mhk_track *, void *)", "56 57 8B 7C 24 0C 8B F1"},
        -- track, box or trap. Nobody can touch it afterwards.
        remove_pickup = {0x486C90, "void (__thiscall *)(mhk_track *, void *)", "56 8B F1 8B 8E 54 01 00 00"},
        -- track, kart. For track.karts.
        add_kart = {0x486CF0, "void (__thiscall *)(mhk_track *, mhk_kart *)", "8B 81 64 01 00 00 83 EC 08"},
        -- track. Karts touch boxes and traps, or each other.
        touch_pickups = {0x486A50, "void (__thiscall *)(mhk_track *)", "55 8B EC 83 E4 F8 81 EC 80 00 00 00"},
        touch_karts = {0x486F00, "void (__thiscall *)(mhk_track *)", "55 8B EC 83 E4 F8 81 EC 10 04 00 00"},
        -- track, kart. Returns how far it is to the finish.
        way_to_finish = {0x4807A0, "float (__thiscall *)(mhk_track *, mhk_kart *)", "83 EC 24 53 56 8B 74 24 30"},
        -- track. Write the results of the two grand prix.
        save_classic_results = {0x485760, "void (__thiscall *)(mhk_track *)", "6A FF 68 C0 0C 58 00"},
        save_extra_results = {0x485BC0, "void (__thiscall *)(mhk_track *)", "6A FF 68 30 0D 58 00"},

        -- frames of a ghost, where, frame. Puts a frame in front of another one or at the end.
        insert_frame = {0x41BC80, "mhk_ghost_frame *(__thiscall *)(mhk_ghost_frames *, mhk_ghost_frame *, " ..
                        "const mhk_ghost_frame *)",
                        "83 EC 08 53 8B D9 8B 53 04 8B 4B 0C 55"},

        -- kart. The part that all karts have in common, and what a computer kart does before it.
        update_kart = {0x411A60, "void (__thiscall *)(mhk_kart *)", "55 8B EC 83 E4 F8 6A FF 68 2E 7B 57 00"},
        update_opponent = {0x41D4B0, "void (__thiscall *)(mhk_kart *)", "55 8B EC 83 E4 F8 6A FF 68 E0 86 57 00"},
        -- kart, state. See mhk_kart.
        set_kart_state = {0x416370, "void (__thiscall *)(mhk_kart *, int)", "64 A1 00 00 00 00 6A FF 68 7B 7E 57 00"},
        -- kart. Puts it on the road again after a trap.
        respawn = {0x411A00, "void (__thiscall *)(mhk_kart *)", "56 8B F1 83 BE B8 01 00 00 01"},
        -- road, kart, chunk. Finds the new chunk of a kart, with walls, falls and laps.
        follow_road = {0x40AE40, "void (__thiscall *)(mhk_road *, mhk_kart *, mhk_chunk *)",
                       "55 8B EC 83 E4 F8 81 EC 44 01 00 00"},
        -- kart, a text that the game does not use
        use_item = {0x414DC0, "void (__thiscall *)(mhk_kart *, const char *)",
                    "64 A1 00 00 00 00 6A FF 68 D8 7D 57 00"},
        -- kart. Takes away what it holds.
        drop_items = {0x413B30, "void (__thiscall *)(mhk_kart *)", "64 A1 00 00 00 00 6A FF 68 08 7C 57 00"},
        -- kart. Stops all of its sounds.
        silence = {0x444FC0, "void (__thiscall *)(mhk_kart *)", "56 57 8B F9 8B 77 24 3B 77 28"},

        -- menu, a command such as "go:screen:mainmenu"
        menu_command = {0x468870, "void (__thiscall *)(mhk_menu *, const mhk_name *)", "6A FF 68 21 EB 57 00"},
        -- menu, one of its popups or nil for the one that Escape opens
        open_popup = {0x474430, "void (__thiscall *)(mhk_menu *, void *)", "64 A1 00 00 00 00 6A FF 68 63 F4 57 00"},
        -- overlay, name. The texts that Menu.ini and Overlay.ini show with [name].
        get_text = {0x43B380, "mhk_string *(__thiscall *)(mhk_overlay *, const mhk_name *)",
                    "64 A1 00 00 00 00 6A FF 68 00 A4 57 00"},
        set_text = {0x43AC40, "void (__thiscall *)(mhk_overlay *, const mhk_name *, const mhk_string *)",
                    "6A FF 68 76 A3 57 00"},
        -- string, text, length
        set_string = {0x4028E0, "mhk_string *(__thiscall *)(mhk_string *, const char *, uint32_t)",
                      "53 8B 5C 24 0C 83 FB FD 55 8B E9"},
        -- overlay, element
        select = {0x43C320, "void (__thiscall *)(mhk_overlay *, const mhk_name *)", "6A FF 68 88 A5 57 00"},
        -- overlay, x, y. The name of the element there, which can be empty.
        element_at = {0x43A990, "const mhk_name *(__thiscall *)(mhk_overlay *, float, float)",
                      "A0 B4 F1 68 00 A8 01 53 55 56 57"},
        -- elements of an overlay, result, name in lower case
        find_element = {0x43D380, "void (__thiscall *)(mhk_elements *, mhk_element_node **, const mhk_name *)",
                        "51 A1 70 F2 68 00 53 55"},

        -- name, kart. Makes an item or the effect of one.
        create_powerup = {0x42ECF0, "mhk_powerup *(__cdecl *)(const mhk_name *, mhk_kart *)",
                          "64 A1 00 00 00 00 8B 4C 24 08 6A FF"},
        -- throw. Chooses where the water bomb lands, and puts the trap there at the end of the flight.
        start_throw = {0x4395D0, "char (__thiscall *)(mhk_throw *)", "83 EC 5C 53 55 56 57 8B F1"},
        end_throw = {0x439A30, "void (__thiscall *)(mhk_throw *)", "56 57 8B F1 E8 37 89 FF FF 8B 46 04"},
    },
}

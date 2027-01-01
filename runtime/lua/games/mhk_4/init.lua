-- Moorhuhn Kart Thunder.

local ffi = require "ffi"

local mhk4 = {name = "Moorhuhn Kart Thunder"}

mhk4.symbols = {
    -- profiles, driver, profile; the driver 0 is the player, and the profile -1 is the current one
    get_money = {0x4C11D0, "int (__thiscall *)(void *, int, int)", "8B 44 24 08 83 F8 FF 75 02 8B 01 8B 54 24 04"},
    -- profiles, driver, money, profile
    set_money = {0x4C1200, "void (__thiscall *)(void *, int, int, int)", "8B 44 24 0C 83 F8 FF 75 02 8B 01 8B 54 24 08"},
    -- The game calls these for every contact of a kart with a face of colreset.lwo or colmesh.lwo. They fill a joint
    -- for the physics and return it: joint settings, joint, contact
    touch_reset_zone = {0x4BEDE0, "void *(__thiscall *)(void *, void *, mhk4_contact *)",
                        "81 EC 90 00 00 00 56 57 8D 4C 24 08"},
    touch_wall = {0x4BE660, "void *(__thiscall *)(void *, void *, mhk4_contact *)",
                  "81 EC 28 01 00 00 53 55 56 8B E9 57"},

    -- The race itself, once per picture: race, input
    update_race = {0x489140, "void (__thiscall *)(mhk4_race *, void *)", "83 EC 0C 53 55 56 57 8B F1"},
    delete_race = {0x4885D0, "void (__thiscall *)(mhk4_race *)", "6A FF 68 E5 0E 52 00 64 A1"},
    -- All karts are through the finish line: writes the records and opens the window with the results.
    show_results = {0x488250, "uint8_t (__thiscall *)(mhk4_race *)", "64 A1 00 00 00 00 6A FF 68 1C 0E 52 00"},
    -- The part of it that sorts the karts and writes highscores and the career
    record_results = {0x487CC0, "void (__thiscall *)(mhk4_race *)", "6A FF 64 A1 00 00 00 00 68 A6 0D 52 00"},
    -- Puts everything on its place for the start, after the track is loaded and when the player starts again
    start_race = {0x488AF0, "void (__thiscall *)(mhk4_race *)", "55 8B EC 83 E4 F8 6A FF 68 FA 0E 52 00"},
    -- race, 0 to hide the boxes with items and take them out of the physics, or 1 to put them back
    show_boxes = {0x487BC0, "void (__thiscall *)(mhk4_race *, int)", "53 8A 5C 24 08 56 57 8B F1 33 FF"},
    update_ranks = {0x484D20, "void (__thiscall *)(mhk4_race *)", "83 EC 58 53 55 8B E9"},
    -- kart, race time, laps; returns 1 if the kart is through the finish line, also on all later calls
    check_finish = {0x496600, "uint8_t (__thiscall *)(mhk4_kart *, float, int)", "83 EC 0C 56 8B F1 8A 86 20 06 00 00"},
    -- One step of the physics for a kart of the game's LAN mode, which has no motor and no driver. It puts the kart
    -- where x, forward and side say: kart, time, length of the step
    update_remote_kart = {0x49E110, "void (__thiscall *)(mhk4_kart *, float, float)", "83 EC 58 53 8B D9 F3 0F 10 4B 78"},
    -- Loads a kart with its driver: kart, renderer, scene, number, entry of config.xml, controls, controls of the
    -- computer for the time after the finish, upgrades, and what they do
    create_kart = {0x499290, "mhk4_kart *(__thiscall *)(mhk4_kart *, void *, void *, int, void *, void *, void *, void *, void *)",
                   "6A FF 68 1B 26 52 00 64 A1"},
    use_item = {0x497250, "void (__thiscall *)(mhk4_kart *)", "55 8B EC 83 E4 F8 81 EC 50 08 00 00"},
    -- What an item does to the kart that it hits: kart, item, number of the attacker, 1 for quad damage, 1 to tell it
    -- the others in the LAN mode, where this does nothing to a kart of another computer
    hit_kart = {0x4969B0, "void (__thiscall *)(mhk4_kart *, int, int, int, int)", "55 8B EC 83 E4 F8 81 EC 04 05 00 00"},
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
    stop_animation = {0x495A10, "void (__thiscall *)(mhk4_kart *, int, float, int)", "56 57 8B 7C 24 0C 8D 04 7F 8B F1"},
    -- Takes a dead kart out of the arena: kart, 0
    remove_kart = {0x495DF0, "void (__thiscall *)(mhk4_kart *, int)", "8A 44 24 04 53 56 33 F6 84 C0"},
    -- How far a point is around the track, from 0 to 255: map, x y z
    track_position = {0x4C0F80, "uint8_t (__thiscall *)(void *, const float *)", "8B C1 8B 48 10 F3 0F 10 50 04"},
    -- The text in the middle before the start: HUD, 0 for "press a key" or 1 for "wait for the others", player
    set_start_text = {0x4929B0, "void (__thiscall *)(void *, int, int)", "8B 44 24 04 85 C0 56 8B F1 75 25"},
    -- The window procedure. After the window was minimized the game waits until it comes back.
    window_procedure = {0x49E760, "long (__stdcall *)(void *, unsigned, unsigned, long)", "8B 54 24 08 83 FA 0F 56 8B 74 24 10"},
    -- program, number of the sound, or 0xFFFF for items without one, where the XACT of Wine crashes
    play_sound = {0x464C80, "void *(__thiscall *)(mhk4_program *, int)", "51 8B 91 64 05 00 00 33 C0 85 D2"},
    -- HUD, number of the kart, x y z; moves the point on the small map and shows it
    move_map_point = {0x492850, "void (__thiscall *)(mhk4_hud *, int, const float *)", "64 A1 00 00 00 00 6A FF 68 CF 1A 52 00"},
    -- The page with the buttons "Mehrspieler", "Highscores" and so on: makes its windows, or shows it
    create_main_page = {0x4AECA0, "void (__thiscall *)(mhk4_menu *)", "55 8B EC 83 E4 F8 6A FF 68 B9 37 52 00"},
    show_main_page = {0x4A8A40, "void (__thiscall *)(mhk4_menu *)", "56 57 8B F1 33 FF 57 8B CE E8 F2 E7 FF FF"},
    -- The page "Einzelrennen", which shows a kart in front of the window. Showing it chooses the first track, class and
    -- laps again, and the functions for the next ones are what its arrows call with an event that they do not look at.
    create_single_page = {0x4B0250, "void (__thiscall *)(mhk4_menu *)", "55 8B EC 83 E4 F8 6A FF 68 A9 3A 52 00"},
    show_single_page = {0x4A9110, "void (__thiscall *)(mhk4_menu *)", "6A FF 68 A0 2E 52 00 64 A1"},
    hide_single_page = {0x4A0F20, "void (__thiscall *)(mhk4_menu *)", "83 EC 08 56 8B 41 60 0F 57 C0"},
    next_track = {0x4A9730, "uint8_t (__thiscall *)(mhk4_menu *, const void *)", "64 A1 00 00 00 00 6A FF 68 CD 2E 52 00"},
    next_class = {0x4A4E90, "uint8_t (__thiscall *)(mhk4_menu *, const void *)", "56 8B F1 8B 86 9C 01 00 00"},
    next_laps = {0x4A4FA0, "uint8_t (__thiscall *)(mhk4_menu *, const void *)", "56 8B F1 8B 86 98 01 00 00 83 E8 03"},
    -- The page with the best times of single races: menu, 1 if its button for going back leads to the main page
    create_highscores_page = {0x4B41A0, "void (__thiscall *)(mhk4_menu *)", "55 8B EC 83 E4 F8 6A FF 68 7F 44 52 00"},
    show_highscores_page = {0x4A6470, "void (__thiscall *)(mhk4_menu *, int)", "53 55 56 8B F1 57 33 ED 33 DB"},
    -- The whole menu, once per picture; returns what the program has to do next
    update_menu = {0x4A4300, "int (__thiscall *)(mhk4_menu *)", "53 56 8B F1 8B 86 A0 00 00 00 85 C0"},
    delete_menu = {0x4AE240, "void (__thiscall *)(mhk4_menu *)", "6A FF 68 B9 35 52 00 64 A1"},
    -- What each kart has of its own, after the scene with the rest of all karts: kart, time, step, camera
    draw_kart = {0x495060, "void (__thiscall *)(mhk4_kart *, float, float, void *)", "56 8B F1 8B 86 80 06 00 00 85 C0 75 6A"},
    -- The last part of the scene of a race, after it come the HUD and the other windows: list, time, step, camera
    draw_projectiles = {0x482690, "void (__thiscall *)(void *, float, float, void *)", "55 8B EC 83 E4 F8 83 EC 1C 53 8B D9"},
    new = {0x50B1AE, "void *(__cdecl *)(size_t)", "6A 01 FF 74 24 08 E8 73 3E 00 00"},
    -- string, text, length
    set_string = {0x401900, "void *(__thiscall *)(mhk4_string *, const char *, size_t)", "53 8B D9 8B 53 18 83 FA 10"},
}

-- health, quad_damage and hammer are for the arena. The items from feather to electric_ray belong to one driver each,
-- and those of the frog, the turtle, the pumpkin and the alien crash the game with another driver.
mhk4.items = {
    none = -1, speed = 0, oil = 1, shield = 2, rocket = 3, fake_box = 4, freeze = 5, health = 6, quad_damage = 7,
    hammer = 8, feather = 9, bananas = 10, turbine = 11, turbine_2 = 12, turbine_1 = 13, turtle_shell = 14,
    pumpkin = 15, electric_ray = 16, mole_hole = 17,
}
-- What a race is for the program. In the LAN mode the pause menu does not stop the race.
mhk4.sessions = {single = 0, split_screen = 1, lan = 2, career = 3}
-- Who drives a kart: nobody, so that there is no kart, the player, the computer, or somebody in the LAN.
mhk4.drivers = {none = 0, player = 1, computer = 4, remote = 5}
mhk4.states = {menu = 0, race = 1, load_race = 2, delete_race = 3, load_menu = 5, delete_menu = 7}
mhk4.modes = {race = 0, coins = 1, time = 2, last_man_standing = 3}
-- What an object is for the physics. The scene file of a track gives each of its meshes one of these numbers.
mhk4.surfaces = {road = 10, snow = 11, grass = 12, sand = 13, wall = 20, reset_zone = 25}

ffi.cdef [[
#pragma pack(push, 1)
typedef struct {
    uint8_t _0[4];
    union { char text[16]; char *pointer; };
    uint32_t size, capacity;    // from a capacity of 16 on it is the pointer
} mhk4_string;
typedef struct {
    void **methods;
    uint8_t _4[0xC - 4];
    float left, right, forward, back;
} mhk4_controls;
typedef struct { void **methods; } mhk4_node;      // method 4 gives the matrix of a part of the scene
typedef struct {
    float fade_in, fade_out, hold;
    uint8_t _C[4];
    float start;
    uint8_t active;
    uint8_t _15[3];
} mhk4_animation;
typedef struct {
    int32_t item, ticks, owner; // the number of a kart
} mhk4_projectile;
typedef struct mhk4_kart mhk4_kart;
typedef struct mhk4_object mhk4_object;
typedef struct { uint8_t _0[0xC]; uint32_t flags; mhk4_object *object; } mhk4_geom; // the flag 16 makes it solid
struct mhk4_object {
    void **methods;
    uint8_t _4[0x258 - 4];
    mhk4_object **children, **children_end;
    uint8_t _260[0x398 - 0x260];
    int32_t kind;               // 5 is a part of a kart that touches things
    uint8_t _39C[0x434 - 0x39C];
    int32_t timer;              // steps of the physics until a box comes back, then -1
    union { mhk4_kart *kart; mhk4_projectile *projectile; }; // what it is a part of
    uint8_t _43C[0x475 - 0x43C];
    uint8_t is_hidden;          // from the scene, but draw_object still draws it
    uint8_t _476[0x48C - 0x476];
    int32_t surface;
    uint8_t _490[4];
    mhk4_geom *geom;
};
typedef struct { uint8_t _0[0x16C]; float transparency; } mhk4_material; // 0 is solid
struct mhk4_kart {
    uint8_t _0[4];
    int32_t number;
    mhk4_controls *controls;
    uint8_t _C[0x54 - 0xC];
    mhk4_object *model;
    uint8_t _58[0x60 - 0x58];
    mhk4_node *chassis;
    uint8_t _64[4];
    int32_t gear;               // 0 before the start, 1 forward, 2 back
    uint8_t _6C[4];
    uint8_t reset;              // 1 puts the kart back onto the track
    uint8_t _71[3];
    float forward[3];
    uint8_t _80[0x8C - 0x80];
    float velocity[3];
    float side[3];              // to the left
    uint8_t _A4[4];
    float x, y, z;
    uint8_t _B4[4];
    void *animation_data[30];   // null if the driver does not have it
    mhk4_animation animations[30];
    uint8_t _400[0x408 - 0x400];
    mhk4_material **materials, **materials_end; // 5 that all karts share, then those of the driver
    uint8_t _410[0x424 - 0x410];
    mhk4_object *shell;         // each step of a LAN kart makes it solid again
    uint8_t _428[0x440 - 0x428];
    uint8_t shows_part[65];     // which parts are in the picture when nothing is broken
    uint8_t _481[0x484 - 0x481];
    mhk4_object *parts[65];     // some can be null
    float base_speed;           // what the computer's drivers start from when they choose their speed
    float speed, force;         // forwardSpeed and forwardForce of config.xml with the upgrades
    uint8_t _594[0x5CC - 0x594];
    int32_t special_item;       // the item that belongs to this driver
    int32_t lap;                // 0 before the start line, then from 1
    uint8_t _5D4[4];
    int32_t rank;               // 0 is the first place
    uint8_t _5DC[0x604 - 0x5DC];
    int32_t health;
    uint8_t _608[0x614 - 0x608];
    int32_t coins;
    int32_t item;
    int32_t checkpoint;         // the last one of three
    uint8_t finished;
    uint8_t _621[3];
    float finish_time;          // when the game noticed it, which can be a picture late
    float best_lap, last_lap, lap_start; // lap_start is the exact time at the last end of a lap
    uint8_t _634[0x644 - 0x634];
    int32_t shield_ticks;       // 100 ticks are a second
    uint8_t _648[0x668 - 0x648];
    int32_t ram_ticks;          // while the turtle shell hurts everybody around it
    uint8_t _66C[4];
    int32_t shell_ticks;        // protects like the shield, but without a sound
};
typedef struct { uint8_t _0[0x48]; mhk4_geom *a, *b; } mhk4_contact; // the two that touch
// The windows are CEGUI::Window *. The one in the middle says "press a key" or "wait for the others".
typedef struct { uint8_t _0[0x5C]; void *start_window; uint8_t _60[0x114 - 0x60]; void *map_points[7]; } mhk4_hud;
typedef struct {
    int32_t session, mode;
    mhk4_string track;
    int32_t track_number, engine_class, laps;
    int32_t drivers[7];         // who drives the karts
    mhk4_string karts[7], names[7];
    int32_t upgrades[7][6];
    int32_t places[7];          // on the grid, 0 is the first one
    int32_t _298[7];
    int32_t highscore;          // the place that the last race got, or -1. The menu then starts with the highscores.
    int32_t _2B8;
    int32_t player;             // index of the player's kart, only for the LAN mode
} mhk4_settings;
typedef struct {
    uint8_t _0[4];
    mhk4_settings *settings;
    void *projectiles;
    uint8_t _C[0x18 - 0xC];
    int32_t player;             // index of the player's kart
    uint8_t _1C[0x41C - 0x1C];
    int32_t result;             // 1 ends the race and goes to the menu, 2 starts it again
    uint8_t _420[0x448 - 0x420];
    double time;                // since the race was loaded
    uint8_t _450[0x4C4 - 0x450];
    mhk4_hud *hud;
    int32_t kart_count;
    mhk4_kart *karts[7];
    uint8_t _4E8[0x510 - 0x4E8];
    uint8_t is_running;         // from the end of the countdown on
    uint8_t _511[3];
    float start_time;           // when that was
    uint8_t _518[0x520 - 0x518];
    uint8_t ready[7];           // in the LAN mode the countdown starts when all karts are
    uint8_t _527[0x53C - 0x527];
    mhk4_object **boxes, **boxes_end;
    uint8_t _544[0x54C - 0x544];
    mhk4_object **special_boxes, **special_boxes_end; // for the items that belong to one driver
    uint8_t _554[0x5C4 - 0x554];
    void *track_map;
} mhk4_race;
typedef struct { uint8_t _0[0x21]; uint8_t escape; } mhk4_input; // 1 after a key was pressed
// The windows are CEGUI::Window *. A page fades in half a second, and then it alone gets the mouse and the keyboard.
typedef struct {
    uint8_t _0[0x28];
    double time;
    uint8_t _30[0x64 - 0x30];
    mhk4_input *input;
    uint8_t _68[0x9C - 0x68];
    float fade_in_start;
    void *fade_in;
    float fade_out_start;
    void *fade_out;
    uint8_t _AC[0xDC - 0xAC];
    void *main_page;
    uint8_t _E0[0xEC - 0xE0];
    void *highscores_button, *options_button, *credits_button;
    uint8_t _F8[0x198 - 0xF8];
    int32_t single_laps, single_class, single_track; // what the page "Einzelrennen" shows
    void *single_page;
    uint8_t _1A8[0xAE0 - 0x1A8];
    int32_t highscores_class, highscores_track, highscores_laps; // laps that are neither 5 nor 8 mean 3
    void *highscores_page;
} mhk4_menu;
typedef struct {
    uint8_t _0[4];
    mhk4_settings settings;     // of the last or the next race
    uint8_t _2C4[4];
    int32_t *profiles;          // the first number is the current profile
    uint8_t _2CC[0x2D8 - 0x2CC];
    void *root_window;
    uint8_t _2DC[0x38C - 0x2DC];
    int32_t state;              // mhk4.states
    mhk4_menu *menu;
    mhk4_race *race;
} mhk4_program;
#pragma pack(pop)
]]

local program = ffi.cast("mhk4_program **", 0x554320)

-- The windows of the menus and the HUD belong to the library CEGUI 0.5. The game's own ones come from the files *.layout
-- in D/Mhkart4/menu, which show the types and properties that a window can have.
ffi.cdef [[
void *__stdcall GetModuleHandleA(const char *);
void *__stdcall GetProcAddress(void *, const char *);
typedef struct { double _[19]; } cegui_string;
typedef struct { float scale_x, x, scale_y, y; } cegui_position;
typedef struct { uint32_t methods; void *callback; uintptr_t object; } cegui_slot;
typedef uint8_t (__thiscall *cegui_callback)(uintptr_t, const void *);
]]
local gui = {}
mhk4.gui = gui

local function import(name, ctype)
    local address = ffi.C.GetProcAddress(ffi.C.GetModuleHandleA("CEGUIBase.dll"), name)
    if address == nil then error("CEGUIBase.dll has no " .. name) end
    return ffi.cast(ctype, address)
end
local new_string = import("??0String@CEGUI@@QAE@PBE@Z", "void *(__thiscall *)(cegui_string *, const char *)")
local delete_string = import("??1String@CEGUI@@QAE@XZ", "void (__thiscall *)(cegui_string *)")
local text_of = import("?c_str@String@CEGUI@@QBEPBDXZ", "const char *(__thiscall *)(const void *)")
local manager = import("?ms_Singleton@?$Singleton@VWindowManager@CEGUI@@@CEGUI@@1PAVWindowManager@2@A", "void **")
local create_window = import("?createWindow@WindowManager@CEGUI@@QAEPAVWindow@2@ABVString@2@0@Z",
                             "void *(__thiscall *)(void *, const cegui_string *, const cegui_string *)")
local destroy_window = import("?destroyWindow@WindowManager@CEGUI@@QAEXPAVWindow@2@@Z", "void (__thiscall *)(void *, void *)")
local add_window = import("?addChildWindow@Window@CEGUI@@QAEXPAV12@@Z", "void (__thiscall *)(void *, void *)")
local set_property = import("?setProperty@PropertySet@CEGUI@@QAEXABVString@2@0@Z",
                            "void (__thiscall *)(void *, const cegui_string *, const cegui_string *)")
local set_text = import("?setText@Window@CEGUI@@QAEXABVString@2@@Z", "void (__thiscall *)(void *, const cegui_string *)")
local get_text = import("?getText@Window@CEGUI@@QBEABVString@2@XZ", "const void *(__thiscall *)(void *)")
local set_position = import("?setPosition@Window@CEGUI@@QAEXABVUVector2@2@@Z",
                            "void (__thiscall *)(void *, const cegui_position *)")
local set_visible = import("?setVisible@Window@CEGUI@@QAEX_N@Z", "void (__thiscall *)(void *, int)")
local set_enabled = import("?setEnabled@Window@CEGUI@@QAEX_N@Z", "void (__thiscall *)(void *, int)")
local set_modal = import("?setModalState@Window@CEGUI@@QAEX_N@Z", "void (__thiscall *)(void *, int)")
local set_alpha = import("?setAlpha@Window@CEGUI@@QAEXM@Z", "void (__thiscall *)(void *, float)")
local to_back = import("?moveToBack@Window@CEGUI@@QAEXXZ", "void (__thiscall *)(void *)")
local scroll_position = import("?getScrollPosition@Scrollbar@CEGUI@@QBEMXZ", "float (__thiscall *)(void *)")
local is_hovering = import("?isHovering@ButtonBase@CEGUI@@QBE_NXZ", "uint8_t (__thiscall *)(void *)")
local clicked = import("?EventClicked@PushButton@CEGUI@@2VString@2@B", "void *")
local wheel_turned = import("?EventMouseWheel@Window@CEGUI@@2VString@2@B", "void *")

-- Calls a function with texts in UTF-8 as strings of CEGUI.
local first, second = ffi.new("cegui_string"), ffi.new("cegui_string")
local function with_string(f, window, text)
    new_string(first, text)
    f(window, first)
    delete_string(first)
end
local function with_strings(f, object, a, b)
    new_string(first, a)
    new_string(second, b)
    local result = f(object, first, second)
    delete_string(second)
    delete_string(first)
    return result
end

function gui.set(window, property, value) with_strings(set_property, window, property, value) end

-- The name must be a new one. The type is one of Speed.scheme.
function gui.create(parent, kind, name, properties)
    local window = with_strings(create_window, manager[0], kind, name)
    for property, value in pairs(properties) do gui.set(window, property, value) end
    add_window(parent, window)
    return window
end

function gui.destroy(window)
    set_modal(window, 0)
    destroy_window(manager[0], window)
end

function gui.set_text(window, text) with_string(set_text, window, text) end
function gui.text(window) return ffi.string(text_of(get_text(window))) end
function gui.show(window, visible) set_visible(window, visible and 1 or 0) end
function gui.enable(window, enabled) set_enabled(window, enabled and 1 or 0) end
function gui.set_alpha(window, alpha) set_alpha(window, alpha) end
function gui.move_to_back(window) to_back(window) end
function gui.is_hovered(button) return is_hovering(button) ~= 0 end
function gui.scroll_position(scrollbar) return scroll_position(scrollbar) end

local position = ffi.new("cegui_position")
-- The upper left corner in pixels of the parent
function gui.move(window, x, y)
    position.x, position.y = x, y
    set_position(window, position)
end

-- CEGUI calls a method of an object, and the object is only a number here. The event of the mouse wheel says how far it was
-- turned.
local handlers = {}
local on_event = ffi.cast("cegui_callback", function(number, event)
    local ok, message = pcall(handlers[tonumber(number)], event)
    if not ok then idlemod.log("error in a handler of a window: %s", message) end
    return 1
end)
local new = idlemod.func(mhk4.symbols.new)
local connection = ffi.new("void *[2]") -- the object and its counter
local delete_connection = import("??1?$RefCounted@VBoundSlot@CEGUI@@@CEGUI@@QAE@XZ", "void (__thiscall *)(void **)")

local function subscribe(window, event, handler)
    handlers[#handlers + 1] = handler
    local slot = ffi.cast("cegui_slot *", new(ffi.sizeof("cegui_slot")))
    slot.methods, slot.callback, slot.object = 0x52C3FC, on_event, #handlers
    local events = ffi.cast("uint8_t *", window) + 0x10
    local method = ffi.cast("void *(__thiscall **)(void *, void **, void *, cegui_slot *)", ffi.cast("void ***", events)[0])[2]
    method(events, connection, event, slot)
    delete_connection(connection)
end

function gui.on_click(window, handler) subscribe(window, clicked, function() handler() end) end

-- handler(change) runs when the mouse wheel turns over the window or over a part of it that has no use for it. Up is
-- above 0.
function gui.on_wheel(window, handler)
    subscribe(window, wheel_turned, function(event)
        handler(ffi.cast("const float *", ffi.cast("const uint8_t *", event) + 0x24)[0])
    end)
end

function mhk4.program()
    if program[0] ~= nil then return program[0] end
end

-- The race that is running.
function mhk4.race()
    local p = program[0]
    if p ~= nil and p.state == 1 and p.race ~= nil then return p.race end
end

function mhk4.player()
    local race = mhk4.race()
    if race then return race.karts[race.player] end
end

local draw_method = ffi.typeof("void (__thiscall *)(mhk4_object *, double, void *)")

-- Draws an object at once. This works after the scene, for example in a hook of draw_kart.
function mhk4.draw_object(object, time, camera) ffi.cast(draw_method, object.methods[19])(object, time, camera) end

-- The karts of the other drivers.
function mhk4.rivals()
    local list, race = {}, mhk4.race()
    for i = 0, race and race.kart_count - 1 or -1 do
        if i ~= race.player then list[#list + 1] = race.karts[i] end
    end
    return list
end

local get_money = idlemod.func(mhk4.symbols.get_money)
local set_money = idlemod.func(mhk4.symbols.set_money)

-- The player's money of the career, or nil if there is no profile. The shop shows a new amount when it opens again.
local function profiles()
    local p = program[0]
    if p ~= nil and p.profiles ~= nil and p.profiles[0] >= 0 then return p.profiles end
end

function mhk4.money()
    local list = profiles()
    if list then return get_money(list, 0, -1) end
end

function mhk4.set_money(amount)
    local list = profiles()
    if list then set_money(list, 0, amount, -1) end
end

return mhk4

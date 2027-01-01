-- Moorhuhn Kart 3.

local ffi = require "ffi"

local mhk3 = {name = "Moorhuhn Kart 3"}

mhk3.symbols = {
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

    -- Fills the minimap and the rest of the display, once for each picture. Dots 0 to 5 are the karts, 6 to 17 are blue.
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
    change_page = {0x4C74A0, "void (__thiscall *)(mhk3_menu *, mhk3_page *)", "56 8B F1 8B 4E 64 85 C9 74 05 8B 01 FF 50 0C"},
    click_sound = {0x4C74C0, "void (__thiscall *)(mhk3_menu *)", "56 8B F1 8B 4E 60 8B 56 40 F3 0F 2A 82 08 0A 00 00"},
    -- memory of the game: size in bytes
    new = {0x50A690, "void *(__cdecl *)(uint32_t)", "56 8B 74 24 08 EB 10 56 E8 87 4E 00 00"},
    subscriber_methods = 0x543608, -- of an object that CEGUI calls after a click in the main menu

    -- Counts laps and finds out who is through the finish.
    count_laps = {0x4A6480, "void (__thiscall *)(mhk3_race *)", "55 8B EC 83 E4 F8 6A FF 68 1C 1E 53 00"},
    -- kart, time, seconds: one step of the physics, 100 for each second
    move_kart = {0x4FF1A0, "void (__thiscall *)(mhk3_kart *, double, double)", "55 8B EC 83 E4 F8 6A FF 68 CB A8 53 00"},
    -- race scene, time, camera: draws the world
    draw_scene = {0x40E870, "void (__thiscall *)(void *, double, void *)", "55 8B EC 83 E4 F8 6A FF 68 18 DA 53 00"},
    -- hud, event: the player has typed a name for the high scores
    save_highscore = {0x4DD8A0, "bool (__thiscall *)(mhk3_hud *, const void *)", "53 8B 1D C4 F0 53 00 55 56 8B F1 33 C0 57"},
    resume_clock = {0x4EC820, "void (__thiscall *)(mhk3_clock *)", "83 EC 08 56 8B F1 80 3E 00"},
    -- race, off
    mute_race = {0x4A5330, "void (__thiscall *)(mhk3_race *, bool)", "8A 44 24 04 53 56 8B F1 84 C0"},
    -- What a stamper and moving walls do to a kart
    press_kart = {0x4FD870, "void (__thiscall *)(mhk3_kart *)", "83 EC 18 55 56 8B F1 F3 0F 10 86 BC 28 00 00"},
    crush_kart = {0x4FEF10, "void (__thiscall *)(mhk3_kart *)", "83 EC 18 55 56 8B F1 F3 0F 10 86 C0 28 00 00"},
    -- kart, position: an explosion, which also removes the rocket, froster and shrinker of the kart
    explode = {0x4FD9C0, "void (__thiscall *)(mhk3_kart *, const mhk3_vector *)",
               "83 EC 18 53 55 56 8B F1 8B 86 2C 27 00 00"},
    add_normal = {0x4D56A0, "void (__thiscall *)(mhk3_normals *, const mhk3_vector *)", "56 8B F1 8B 46 10 8B 4E 08 40 3B C8"},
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

-- Two more are in the game's list, 8 (rocket) and 9 (oil), but nothing happens when a kart uses them.
mhk3.items = {
    none = 0, shield = 1, magnet = 2, shrinker = 3, froster = 4, turbo = 5, mine = 6, homing_rocket = 7, weight = 10,
    soap = 11, flash = 12,
}

ffi.cdef [[
#pragma pack(push, 1)
typedef struct { float x, y, z; } mhk3_vector;
typedef struct {
    float max_speed, turbo_speed, acceleration, steering, _10, _14;
    float braking, rolling;         // what the speed changes in each step without gas
    float gravity;                  // fall_speed grows by this in each step
} mhk3_parameters;
typedef struct {
    void **methods;
    uint8_t _4[0x44 - 0x4];
    float scale;
    uint8_t _48[0x74 - 0x48];
    int32_t has_matrix;             // 1 for a kart: its place is the matrix, and move_object changes nothing
    uint8_t _78[0x21C - 0x78];
    float matrix[16];
} mhk3_object;
typedef struct { void **methods; } mhk3_sound;
typedef struct { uint8_t _0[4]; void **list; } mhk3_animations;
// The game reads the controls of a kart with virtual methods. This is what it uses in a LAN game for the others.
typedef struct {
    void **methods;
    int32_t left, right, accelerate, brake;
    uint8_t _14, fire;
    uint8_t _16[2];
} mhk3_net_controls;
typedef struct { uint8_t _0[0x14]; } mhk3_normals;
typedef struct {
    void **methods;
    uint8_t _4[0x8 - 0x4];
    void *controls;
    mhk3_parameters *parameters;    // every kart has its own
    int32_t number;                 // index in the race
    uint8_t _14[0x18 - 0x14];
    mhk3_object *body;
    uint8_t _1C[0x154 - 0x1C];
    mhk3_sound *engine_sound;       // the first one of 23, some can be null
    mhk3_sound *flash_sound, *explosion_sound, *laugh_sound;
    uint8_t _164[0x1A8 - 0x164];
    mhk3_sound *shrink_sound;
    uint8_t _1AC[0x1D4 - 0x1AC];
    int32_t section;                // of the track
    uint8_t _1D8[0x205 - 0x1D8];
    uint8_t can_drive;
    uint8_t _206[0x211 - 0x206];
    uint8_t is_on_line;             // touches the start line
    uint8_t _212[0x23C - 0x212];
    int32_t lap;                    // -1 before the start line, then from 0
    uint8_t _240[0x270 - 0x240];
    int32_t rank;                   // 0 is the first place
    uint8_t _274[0x2A4 - 0x274];
    float driven_time;              // seconds since the start, stops at the finish
    uint8_t _2A8[0x324 - 0x2A8];
    mhk3_vector position;
    uint8_t _330[0x39C - 0x330];
    float matrix[16];               // rows: right, up, forward, position
    uint8_t _3DC[0x471 - 0x3DC];
    uint8_t finished;
    uint8_t _472[0x590 - 0x472];
    int32_t item;
    uint8_t _594[0x1ED8 - 0x594];
    mhk3_object *rocket_object;
    uint8_t _1EDC[0x1F10 - 0x1EDC];
    mhk3_vector rocket;             // what is not in the world has the height -100
    uint8_t _1F1C[0x1F4C - 0x1F1C];
    int32_t rocket_flies;
    uint8_t _1F50[0x1FE8 - 0x1F50];
    float rocket_active;            // a hit of its driver clears this, but the rocket goes on
    uint8_t _1FEC[0x201C - 0x1FEC];
    int32_t rocket_owner;           // whose rocket hit this kart, or -1
    uint8_t _2020[0x2050 - 0x2020];
    int32_t rocket_target;          // the kart it hits, or -1
    uint8_t _2054[0x2060 - 0x2054];
    mhk3_object *magnet_object;
    uint8_t _2064[0x2090 - 0x2064];
    mhk3_vector magnet;
    uint8_t _209C[0x20CC - 0x209C];
    int32_t magnet_owner;           // whose magnet holds this kart, or -1
    uint8_t _20D0[0x2100 - 0x20D0];
    struct { float value; uint8_t _4[0x30]; } soap_time[3]; // since the use, 0 without a bubble
    uint8_t _219C[0x21A4 - 0x219C];
    struct { mhk3_vector at; uint8_t _C[0x38]; } soap[3];
    uint8_t _2270[0x22E0 - 0x2270];
    mhk3_object *soap_object[3];
    uint8_t _22EC[0x2310 - 0x22EC];
    float froster_time;             // since the use, 0 if there is none
    uint8_t _2314[0x234C - 0x2314];
    mhk3_vector froster;
    uint8_t _2358[0x2428 - 0x2358];
    float shrinker_time;
    uint8_t _242C[0x2464 - 0x242C];
    mhk3_vector shrinker;
    uint8_t _2470[0x25F8 - 0x2470];
    mhk3_vector mine;
    uint8_t _2604[0x2634 - 0x2604];
    int32_t mine_owner;             // whose mine hit this kart, or -1
    uint8_t _2638[0x2644 - 0x2638];
    mhk3_object *mine_object;
    uint8_t _2648[0x271C - 0x2648];
    int32_t weight_owner;           // whose weight fell on this kart, or -1
    uint8_t _2720[0x2734 - 0x2720];
    mhk3_animations *driver_animations, *kart_animations;
    uint8_t _273C[0x277C - 0x273C];
    int32_t crash_of_driver, crash_of_kart; // positions in the lists of animations
    uint8_t _2784[0x2790 - 0x2784];
    int32_t slipping, freezing;
    uint8_t _2798[0x2814 - 0x2798];
    int32_t animation_step;         // 2 starts the two animations
    int32_t driver_animation;
    uint8_t _281C[0x2820 - 0x281C];
    int32_t kart_animation;
    uint8_t _2824[0x282C - 0x2824];
    float animation_time;           // seconds that they last
    uint8_t _2830[0x2834 - 0x2830];
    float turbo_time;
    uint8_t _2838[0x283C - 0x2838];
    float shield_time;              // seconds
    float magnet_delay;             // since the use, -1 once it is placed
    float mine_delay;
    float soap_speed[3];
    uint8_t _2854[0x286C - 0x2854];
    mhk3_vector soap_direction[3];  // 0 before the bubble leaves the kart
    void *wind, *belt;              // zone that pushes the kart in this step, or null
    uint8_t _2898[0x289C - 0x2898];
    float held_time;                // effects of the items of others, in seconds left
    mhk3_vector held_by;            // the place of the magnet
    float frozen_time, shrunk_time;
    float mine_time;
    float weight_time;
    float pressed_time;             // since a stamper hit the kart
    float crushed_time;             // since the kart was between moving walls
    float fall_time;                // since the kart fell into a fall zone
    float blind_time;
    float slip_time;
    float rocket_delay;             // since the use, -1 once it flies
    uint8_t _28D4[0x28E0 - 0x28D4];
    float rocket_time;
    uint8_t _28E4[0x28E8 - 0x28E4];
    mhk3_vector before;             // the position before the last step without a wall
    uint8_t _28F4[0x2900 - 0x28F4];
    float speed, top_speed;         // for each step
    mhk3_vector direction;
    uint8_t _2914[0x2920 - 0x2914];
    uint8_t is_reversing;
    uint8_t _2921[0x2938 - 0x2921];
    mhk3_vector *path, *path_end;   // the way of a rocket around the track
    uint8_t _2940[0x2958 - 0x2940];
    float ground[4];                // height below each wheel, -100 if there is nothing
    float shadow;                   // height below the middle
    uint8_t _296C[0x2980 - 0x296C];
    uint8_t over_fall[4];           // the kart falls if all wheels are over a fall zone
    uint8_t _2984[0x2988 - 0x2984];
    float fall_speed;
    uint8_t _298C[0x299C - 0x298C];
    mhk3_normals normals[5];        // of the last places below each wheel, the kart leans like their average
    mhk3_vector wall, wall_normal;  // contact with a wall
    float wall_depth;               // 0 without one
    uint8_t _2A1C[0x2A34 - 0x2A1C];
    float push_depth;               // contact with another kart
    uint8_t _2A38[0x2A40 - 0x2A38];
    mhk3_vector slide;              // what is left of the last movement
    uint8_t _2A4C[0x2AB0 - 0x2A4C];
    int32_t rocket_path;            // index of the point it flies to
    mhk3_vector rocket_direction;
    int32_t rocket_prey;            // a kart that is near, the target after 16 more points
    int32_t rocket_points;
    uint8_t _2AC8[0x2ACC - 0x2AC8];
    uint8_t is_airborne;
    uint8_t _2ACD[0x2AD0 - 0x2ACD];
} mhk3_kart;
typedef struct {
    uint8_t _0[0xBC];
    int32_t driver, kart;           // from 0
    char name[32];                  // UTF-8
    uint8_t _E4[0xE8 - 0xE4];
    int32_t start_place;            // on the grid, from 0
    uint8_t _EC[0x104 - 0xEC];
    float lap_times[21];            // seconds, the last race wrote them
    uint8_t _158[0x164 - 0x158];
} mhk3_player;
typedef struct {
    uint8_t _0[0x28];
    int32_t mode;                   // 0 is a time trial, 1 one race, 2 a race where the last kart drops out, 3 a cup
    uint8_t _2C[0x38 - 0x2C];
    int32_t connection;             // 1 is a split screen, 2 the network
    uint8_t _3C[0x60 - 0x3C];
    int32_t engine_class;           // 0 to 2 are 50, 100 and 150 cc
    uint8_t _64[0x94 - 0x64];
    int32_t track;                  // from 0
    uint8_t _98[0xC8 - 0x98];
    int32_t laps;
    uint8_t _CC[0xD8 - 0xCC];
    mhk3_player players[6];
    uint8_t is_host;                // 0 for a guest in a network game
    uint8_t _931[0x934 - 0x931];
    int32_t controls[6];            // 0 to 2 are keyboards, 3 the network, 5 the computer
    uint8_t is_next;                // the next race begins without the menu
    uint8_t _94D;
    uint8_t show_scores;            // the menu opens with the high scores
    uint8_t _94F, is_record;
    uint8_t _951[0xA52 - 0x951];
    int32_t trial_class, trial_laps, trial_kart; // what the page for time trials shows
    uint8_t _A5E[0xA7A - 0xA5E];
    int32_t trial_track;
} mhk3_settings;
typedef struct {
    uint8_t runs;
    uint8_t _1[0x20 - 0x1];
    float time;                     // seconds
} mhk3_clock;
typedef struct {
    void **methods;
    uint8_t _4[0xC - 0x4];
    void *window;                   // of CEGUI
} mhk3_page;
typedef struct {
    uint8_t _0[4];
    uint8_t is_over;                // ends the program
    uint8_t starts_race;
    uint8_t _6[0x40 - 0x6];
    mhk3_settings *settings;
    uint8_t _44[0x64 - 0x44];
    mhk3_page *page;                // that is open
    mhk3_page *intro, *main;
    mhk3_page *time_trial;
    uint8_t _74[0x80 - 0x74];
    mhk3_page *lan;                 // of a network game
} mhk3_menu;
typedef struct {
    uint8_t _0[0x58];
    void *sheet;                    // the window of CEGUI around everything
    uint8_t _5C[0x74 - 0x5C];
    void *restart_button;           // in the window that opens with Escape
    uint8_t _78[0x288 - 0x78];
    void *name_box;                 // where the player types a name for the high scores
} mhk3_hud;
typedef struct {
    uint8_t _0[4];
    mhk3_kart *karts[7];
    int32_t player;                 // index of the player's kart
    int32_t second_player;          // with a split screen
    uint8_t _28[0x30 - 0x28];
    mhk3_settings *settings;
    uint8_t _34[0x38 - 0x34];
    void *map;
    uint8_t is_over;
    uint8_t _3D[0x3E - 0x3D];
    uint8_t is_paused;
    uint8_t _3F[0x4C - 0x3F];
    mhk3_clock *clock;
    double time;                    // starts with the countdown
    float start_time;               // on the clock, 0 before the start
    uint8_t _5C[0x6C - 0x5C];
    void *scene;
    int32_t kart_count;
    int32_t player_count;           // at this computer
    uint8_t _78[0x90 - 0x78];
    int32_t start_state;            // -1 waits for the key, then the countdown
    uint8_t _94[0x98 - 0x94];
    mhk3_hud *hud;
    uint8_t is_decided;             // all drivers are through the finish, and the results come
} mhk3_race;
typedef struct {
    uint8_t _0[0x330];
    int32_t number;                 // of the kart, or that times 5 plus the wheel
    uint8_t _334[0x354 - 0x334];
    int32_t kind;                   // 5 is a wheel, 6 a kart, 7 a reset zone, 8 a fall zone
} mhk3_geometry_data;
typedef struct {
    uint8_t _0[0x10];
    mhk3_geometry_data *data;
} mhk3_geometry;
typedef struct {
    double x, y, z;
    uint8_t _18[0x48 - 0x18];
    mhk3_geometry *a, *b;
} mhk3_contact;
typedef struct {
    uint8_t _0[0x88];
    uint8_t is_solid;               // for the physics, which does not move the karts
    uint8_t _89[0x90 - 0x89];
} mhk3_surface;
#pragma pack(pop)
]]

-- The last race that began to load. The game never clears this pointer.
mhk3.last_race = ffi.cast("mhk3_race **", 0x578040)

-- The race that is running. The karts in it are only valid after loading.
function mhk3.race()
    local race = mhk3.last_race[0]
    if race ~= nil and race.is_over == 0 and race.time > 0 then return race end
end

function mhk3.player()
    local race = mhk3.race()
    if race then return race.karts[race.player] end
end

-- The karts of the other drivers.
function mhk3.rivals()
    local list, race = {}, mhk3.race()
    for i = 0, race and race.kart_count - 1 or -1 do
        if i ~= race.player then list[#list + 1] = race.karts[i] end
    end
    return list
end

-- Is this the index of a kart that somebody drives at this computer?
function mhk3.is_player(race, number)
    return number == race.player or race.player_count == 2 and number == race.second_player
end

-- Rockets that do not belong to the game but to a mod. They have the rocket fields of a kart.
mhk3.extra_rockets = {}

-- Functions that one mod calls and another one hooks. They are here because a function has other bytes after a hook.
-- symbols describes what they do.
mhk3.set_item = idlemod.func(mhk3.symbols.set_item)
mhk3.use_item = idlemod.func(mhk3.symbols.use_item)
mhk3.mute_race = idlemod.func(mhk3.symbols.mute_race)

return mhk3

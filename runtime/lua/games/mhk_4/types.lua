-- C types of Moorhuhn Kart Thunder.

local ffi = require "ffi"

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

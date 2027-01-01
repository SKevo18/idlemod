-- C types of Moorhuhn Kart 2.
-- Addresses and field offsets come from https://github.com/Markimk13/mhk2-experiments
-- (MIT License, Copyright (c) 2026 Markimk13).

local ffi = require "ffi"

ffi.cdef [[
#pragma pack(push, 1)
/* A string of the C++ library. It has its text in itself if the capacity is 15. */
typedef struct { uint32_t _0; union { char text[16]; char *address; }; uint32_t length, capacity; } mhk2_string;
/* The rows are the forward, up and side axis and the position. Never write the fourth column, it has flags. */
typedef struct { float rows[4][4]; } mhk2_matrix;
typedef struct { float x, y, z, _; float turn_x, turn_y, turn_z, _2; } mhk2_velocity;
typedef struct {
    struct {
        uint8_t _0[0x10];
        struct { mhk2_matrix *matrices; void *_4; mhk2_velocity *velocities; } *arrays;
    } *pool;
    int32_t index;
    float offset[3];
} mhk2_body;
typedef struct { uint8_t _0[0x10]; mhk2_matrix matrix; } mhk2_frame;
typedef struct {
    uint8_t _0[0x10];
    struct { void *_0; mhk2_body *body; mhk2_matrix *matrix; } *object;
    uint8_t _14[0x30 - 0x14];
    mhk2_frame *frame;
    uint8_t _34[0x268 - 0x34];
    float accel_factor, speed_factor;
    uint8_t _270[0x294 - 0x270];
    uint32_t touched[10];          /* addresses of the meshes that the vehicle touches */
    int32_t touched_count;
} mhk2_vehicle;
/* Two bodies that touch. A body of several meshes has the number of the mesh in part, any other 0xFFFF. */
typedef struct {
    uint8_t _0[0xB4];
    uint32_t body_a; uint16_t part_a; uint8_t _BA[2];
    uint32_t body_b; uint16_t part_b; uint8_t _C2[0xE0 - 0xC2];
} mhk2_contact;
typedef struct {
    uint8_t _0[0x88];
    uint32_t *borders, *borders_end;   /* meshes that set a kart back */
    uint8_t _90[8];
    uint32_t *gaps, *gaps_end;         /* meshes that let a kart fall */
} mhk2_track;
/* What a player or the computer does with a kart. */
typedef struct {
    uint8_t _0[0x10];
    struct mhk2_car *car;
    float throttle, brake, steering;   /* 0 to 1, 0 to 1, -1 to 1 */
    uint8_t _20[2];
    bool use_item;
} mhk2_controller;
typedef struct mhk2_car {
    uint8_t _0[0x10];
    float position[3];
    float rotation[4];
    uint8_t _2C[0x44 - 0x2C];
    mhk2_vehicle *vehicle;
    uint8_t _48[0x1C0 - 0x48];
    void ***model;
    uint8_t _1C4[0x1F4 - 0x1C4];
    mhk2_controller *controller;
    uint8_t _1F8[0x220 - 0x1F8];
    float progress;                /* how often it was at the start of the path, and the part since then */
    float path;
    uint8_t _228[0x24C - 0x228];
    bool on_road;                  /* has been on the road since the last set-back */
    uint8_t _24D[3];
    float lap_time, best_lap;
    float lap_times[3];
    int32_t laps;                  /* finished laps, the race ends at 3 */
    float hit_time;                /* seconds that a hit still holds the kart */
    bool sliding;                  /* an X field took the wheels */
    uint8_t _26D[3];
    int32_t held_item;
    int32_t active_item;
    float active_item_time;
    uint8_t _27C[0x29C - 0x27C];
    int32_t animation;
    float animation_time;
    uint8_t _2A4[8];
    bool is_phantom;
    uint8_t _2AD[0x2D0 - 0x2AD];
    int32_t state;                 /* 0 grid, 1 countdown, 2 race, 3 and 4 finished, 5 result pages */
    uint8_t _2D4[4];
    int32_t start_result;          /* 1 for a power start, -1 for a failed one, until the animation starts */
    uint8_t _2DC[0x2E8 - 0x2DC];
    void ***engine_sound, ***ground_sound;
    uint8_t _2F0[0x304 - 0x2F0];
    int32_t number;
    uint8_t is_player;
    uint8_t _309[0x31D - 0x309];
    bool looks_back;               /* the slime ball and the black hole then go behind the kart */
    uint8_t _31E[0x350 - 0x31E];
    float position_before[3];
} mhk2_car;
typedef struct { uint8_t _0[0x10]; mhk2_car **cars, **cars_end; uint8_t _18[8]; float race_time; } mhk2_car_manager;
typedef struct {
    uint8_t _0[0x64];
    int32_t track;                     /* from 1 */
    uint8_t _68[0xC8 - 0x68];
    int32_t fade;                      /* 1 fades in, -1 fades out */
    float brightness;
    uint8_t _D0[0x118 - 0xD0];
    int32_t phase;            /* 0 flight over the track, 1 countdown, 2 race, 3 leaves, 4 finished, 5 result pages */
    uint8_t _11C[0x13C - 0x11C];
    float countdown;
    uint8_t _140[0x148 - 0x140];
    bool paused;
} mhk2_race;
typedef struct { uint8_t _0[8]; float time[2]; uint8_t _10[0x10]; int32_t lap[2]; } mhk2_hud;
/* A file with a phantom starts with this, then follow the frames. */
typedef struct {
    char version[0x20];
    int32_t edition, language;
    char machine[0x20];                /* a number of the PC, the game does not show phantoms with its own */
    uint8_t _48[4];
    int32_t track, engine_class, driver;   /* the track from 1, the others from 0 */
    float time, lap_times[3];
    uint8_t _68[4];
} mhk2_phantom;
typedef struct { float time, position[3]; int16_t angles[3]; } mhk2_phantom_frame;
typedef struct {
    uint8_t _0[0x10];
    struct {
        struct {
            uint8_t _0[0x28 + 0x1C];
            int32_t frame_size;
            uint8_t _48[4];
            mhk2_phantom_frame *frames, *frames_end;
        } *first;
    } *sections;
    int32_t section_count;
} mhk2_recorder;
typedef struct {
    uint8_t _0[0x10];
    int32_t engine_class;
    uint8_t _14[8];
    int32_t mode, track, championship, tracks[4];
    uint8_t _38[0x58 - 0x38];
    int32_t drivers[7];                /* by the number of the kart */
    uint8_t _74[0x1FC - 0x74];
    int32_t grid[7];                   /* the kart on each place of the grid in a championship */
    uint8_t _218[0xAA04 - 0x218];
    mhk2_phantom phantoms[3][64];      /* by class and track, both from 0 */
    mhk2_phantom phantom;              /* of this race */
    uint8_t _FB70[0xFD08 - 0xFB70];
    int32_t unlocked_class;
    uint32_t championship_2_classes;   /* a bit for each class whose second championship is open */
} mhk2_parameters;
/* Something in a menu. The menus think that the picture has 800 x 600 points. */
typedef struct {
    int32_t kind;                      /* 0 text, 1 button, 2 line, 3 choice with an arrow on each side */
    int32_t align;                     /* 0 left, 1 right, 2 middle */
    mhk2_string text;
    float x, y, width, height;
    float more_x, more_y, _3C, clip[4];
    bool is_clipped;
    uint8_t _51[3];
} mhk2_item;
typedef struct { uint8_t _0[0x10]; void *picture; } mhk2_texture;
typedef struct {
    uint8_t _0[8];
    bool runs;
    uint8_t _9[0xF4 - 9];
    mhk2_texture *driver_pictures[7];
    uint8_t _110[4];
    mhk2_texture **track_pictures;
    uint8_t _118[0x130 - 0x118];
    uint32_t item_list;
    mhk2_item *items, *items_end;
    uint8_t _13C[4];
    int32_t page;                      /* 0 main menu, 10 and 11 pause */
    uint8_t _144[4];
    int32_t selected;
    int32_t arrow;                     /* the arrow under the mouse: 1 left, 2 right */
    float mouse_time;                  /* above 0 while the user moves the mouse */
    uint8_t _154[4];
    float scale_x, scale_y;            /* pixels for each point */
    uint8_t _160[0x17C - 0x160];
    mhk2_string typed_name;            /* for the high scores, empty until the player types */
    uint8_t _198[0x19D - 0x198];
    bool keep_arrow;                   /* moves the mouse with the arrow when a choice gets a longer text */
    uint8_t _19E[6];
    int32_t score_track, _1A8, score_class;    /* what the pages with the times of time trials show, from 0 */
} mhk2_menu;
typedef struct {
    uint8_t _0[0x18];
    float scale_x, scale_y;
    uint8_t _20[0x34 - 0x20];
    int32_t align;
    uint8_t _38[0x3C - 0x38];
    float area[4];
    float unit_x, unit_y;
} mhk2_drawer;
typedef struct { uint8_t _0[0x24]; float box_respawn, rocket_speed, rocket_arm_delay, rocket_life_time; } mhk2_settings;
#pragma pack(pop)
]]

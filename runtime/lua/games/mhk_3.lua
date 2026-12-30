-- Moorhuhn Kart 3.

local ffi = require "ffi"

local mhk3 = {name = "Moorhuhn Kart 3"}

mhk3.symbols = {
    -- kart, item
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

    -- Fills the minimap, once for each picture. Dots 0 to 5 are the karts, 6 to 17 are blue.
    update_minimap = {0x4A4960, "void (__thiscall *)(mhk3_race *)", "83 EC 28 53 56 8B F1 83 BE 90 00 00 00 FF"},
    show_dot = {0x4D6260, "void (__thiscall *)(void *, int)", "53 8B D9 8B 43 14 8B 48 74 57 33 FF"},
    hide_dot = {0x4D62A0, "void (__thiscall *)(void *, int)", "53 8B D9 8B 43 14 8B 48 74 57 33 FF"},
    move_dot = {0x4D6130, "void (__thiscall *)(void *, int, float, float)", "64 A1 00 00 00 00 6A FF 68 B9 5F 53 00"},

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
typedef struct { float max_speed, turbo_speed, acceleration; } mhk3_parameters;
typedef struct {
    uint8_t _0[0x44];
    float scale;
} mhk3_object;
typedef struct {
    uint8_t _0[0xC];
    mhk3_parameters *parameters;    // every kart has its own
    int32_t number;                 // index in the race
    uint8_t _14[0x18 - 0x14];
    mhk3_object *body;
    uint8_t _1C[0x1D4 - 0x1C];
    int32_t section;                // of the track
    uint8_t _1D8[0x205 - 0x1D8];
    uint8_t can_drive;
    uint8_t _206[0x23C - 0x206];
    int32_t lap;                    // -1 before the start line, then from 0
    uint8_t _240[0x270 - 0x240];
    int32_t rank;                   // 0 is the first place
    uint8_t _274[0x324 - 0x274];
    mhk3_vector position;
    uint8_t _330[0x471 - 0x330];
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
    uint8_t _1FEC[0x2050 - 0x1FEC];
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
    uint8_t _22EC[0x25F8 - 0x22EC];
    mhk3_vector mine;
    uint8_t _2604[0x2644 - 0x2604];
    mhk3_object *mine_object;
    uint8_t _2648[0x283C - 0x2648];
    float shield_time;              // seconds
    float magnet_delay;             // since the use, -1 once it is placed
    float mine_delay;
    float soap_speed[3];
    uint8_t _2854[0x286C - 0x2854];
    mhk3_vector soap_direction[3];  // 0 before the bubble leaves the kart
    uint8_t _2890[0x289C - 0x2890];
    float held_time;                // effects of the items of others, in seconds left
    uint8_t _28A0[0x28B4 - 0x28A0];
    float mine_time;
    uint8_t _28B8[0x28C4 - 0x28B8];
    float fall_time;                // since the kart fell into a fall zone
    uint8_t _28C8[0x28CC - 0x28C8];
    float slip_time;
    uint8_t _28D0[0x28E0 - 0x28D0];
    float rocket_time;
    uint8_t _28E4[0x28E8 - 0x28E4];
    mhk3_vector before;             // the position before the last step without a wall
    uint8_t _28F4[0x2900 - 0x28F4];
    float speed;                    // for each step
    uint8_t _2904[0x2908 - 0x2904];
    mhk3_vector direction;
    uint8_t _2914[0x2920 - 0x2914];
    uint8_t is_reversing;
    uint8_t _2921[0x2938 - 0x2921];
    mhk3_vector *path, *path_end;   // the way of a rocket around the track
    uint8_t _2940[0x2958 - 0x2940];
    float ground[4];                // height below each wheel, -100 if there is nothing
    uint8_t _2968[0x2980 - 0x2968];
    uint8_t over_fall[4];           // the kart falls if all wheels are over a fall zone
    uint8_t _2984[0x2988 - 0x2984];
    float fall_speed;
    uint8_t _298C[0x2A00 - 0x298C];
    mhk3_vector wall, wall_normal;  // contact with a wall
    float wall_depth;               // 0 without one
    uint8_t _2A1C[0x2AB0 - 0x2A1C];
    int32_t rocket_path;            // index of the point it flies to
    mhk3_vector rocket_direction;
    int32_t rocket_prey;            // a kart that is near, the target after 16 more points
    int32_t rocket_points;
    uint8_t _2AC8[0x2ACC - 0x2AC8];
    uint8_t is_airborne;
    uint8_t _2ACD[0x2AD0 - 0x2ACD];
} mhk3_kart;
typedef struct {
    uint8_t _0[0x28];
    int32_t mode;                   // 0 is a time trial, 2 a race without laps where the last kart drops out
    uint8_t _2C[0x38 - 0x2C];
    int32_t connection;             // 1 is a split screen, 2 the network
    uint8_t _3C[0xC8 - 0x3C];
    int32_t laps;
} mhk3_settings;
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
    uint8_t _3F[0x50 - 0x3F];
    double time;                    // starts with the countdown
    uint8_t _58[0x6C - 0x58];
    void *scene;
    int32_t kart_count;
    int32_t player_count;           // at this computer
    uint8_t _78[0x90 - 0x78];
    int32_t start_state;            // -1 waits for the key, then the countdown
    uint8_t _94[0x98 - 0x94];
    void *hud;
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

-- set_item(kart, item): puts an item into the slot of a kart
mhk3.set_item = idlemod.func(mhk3.symbols.set_item)

return mhk3

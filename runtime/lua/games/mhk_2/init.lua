-- Moorhuhn Kart 2 XXL, German V1.0 of March 2004.
-- Addresses and field offsets come from https://github.com/Markimk13/mhk2-experiments
-- (MIT License, Copyright (c) 2026 Markimk13).

local ffi = require "ffi"

local mhk2 = {name = "Moorhuhn Kart 2 XXL V1.0"}

mhk2.symbols = {
    -- car, item
    activate_powerup = {0x42D320, "void (__thiscall *)(void *, int)", "56 57 8B F1 E8 87 FB FF FF"},
    -- menu; starts the race that the game parameters describe
    start_race = {0x4122E0, "int (__thiscall *)(void *)", "6A FF 68 BF 6F 58 00"},
    -- vehicle, seconds; adds the forces of the engine, the wheels and the air for one step of the physics
    drive = {0x43F700, "void (__cdecl *)(mhk2_vehicle *, float)", "81 EC D0 00 00 00 53"},
    -- physics, pairs of bodies that are close, how many, room for the contacts, how many fit; returns the contacts found
    find_contacts = {0x4DC870, "unsigned (__cdecl *)(void *, void *, unsigned, mhk2_contact *, unsigned)",
                     "83 EC 54 8B 4C 24 60"},
    -- physics; writes down for each vehicle which meshes it touches
    note_contacts = {0x43F2D0, "void *(__cdecl *)(void *)", "83 EC 40 53 57 8B 7C 24 4C"},
    -- car; ends the siren, shield or turbo that is running
    end_powerup = {0x42CEB0, "void (__thiscall *)(void *)", "56 8B F1 8B 86 74 02 00 00"},
    -- race; loads the track and the karts
    load_race = {0x408540, "int (__thiscall *)(mhk2_race *)", "6A FF 68 7E 65 58 00"},
    -- race; frees the race and writes settings.dat
    exit_race = {0x4038D0, "int (__thiscall *)(mhk2_race *)", "56 57 68 F4 5D 59 00"},
    -- race, seconds; everything that a race does in a frame, except for the drawing
    update_race = {0x4067B0, "bool (__thiscall *)(mhk2_race *, float)", "6A FF 68 B8 5F 58 00"},
    -- race; puts all karts back on the grid, after the loading and for "repeat the race"
    reset_race = {0x4061E0, "void (__thiscall *)(mhk2_race *)", "6A FF 64 A1 00 00 00 00"},
    -- race, name; opens the pause menu when the window loses the focus
    race_event = {0x4035C0, "void (__thiscall *)(mhk2_race *, const char *, int, int)", "6A FF 68 D0 5D 58 00"},
    -- physics, seconds
    update_physics = {0x469060, "void (__thiscall *)(void *, float)", "D9 44 24 04 57 8B F9"},
    -- car, seconds
    update_car = {0x4318F0, "void (__thiscall *)(mhk2_car *, float)", "6A FF 68 BA 91 58 00"},
    -- car
    draw_car = {0x42E4C0, "void (__thiscall *)(mhk2_car *)", "51 55 56 8B F1 8B 06 57"},
    -- car + 0x2C, message, text; a hit, the start line, or a place on the track. Returns 1 if a shield took the hit.
    car_message = {0x4305F0, "float (__thiscall *)(uint8_t *, int, const char *)", "6A FF 68 E8 90 58 00"},
    -- controller, seconds; the thinking of a computer kart
    update_computer = {0x43A4E0, "void (__thiscall *)(mhk2_controller *, float)", "83 EC 78 53 56 8B F1"},
    -- car manager + 4, message, number of the car; a kart takes an item box
    take_box = {0x437BE0, "int (__thiscall *)(void *, int, int)", "6A FF 68 D8 97 58 00"},
    -- car manager, car; how far a kart is in front of the player, for the speed of the computer karts
    lead = {0x437830, "float (__thiscall *)(void *, mhk2_car *)", "51 56 8B F1 8B 4E 1C"},
    -- car manager; makes up times for all karts that are not through when the player is
    estimate_times = {0x437920, "void (__thiscall *)(void *)", "83 EC 10 53 55 56 57 8B E9"},
    -- input, name of an action; 0 if it is not used
    read_input = {0x45C890, "float (__thiscall *)(void *, const char *)", "51 53 55 56 57 8B F9"},
    -- returns the object that reads the keyboard and the mouse
    input = {0x4016A0, "void *(__cdecl *)(void)", "6A FF 68 EB 5C 58 00"},
    -- texts, result, number, line
    get_text = {0x490C70, "mhk2_string *(__thiscall *)(void *, mhk2_string *, int, int)", "51 56 8B F1 8D 44 24 10"},
    -- messages, name; returns the number of a message
    message_id = {0x465380, "int (__thiscall *)(void *, const char *)", "6A FF 68 50 C4 58 00"},
    -- vehicle, 0; moves the body of a vehicle to its matrix
    move_body = {0x4D3510, "void (__cdecl *)(mhk2_vehicle *, int)", "8B 54 24 04 8B 42 24"},
    -- frame; tells the graphics that a frame has moved
    update_frame = {0x53B220, "void *(__cdecl *)(mhk2_frame *)", "8B 44 24 04 33 C9"},
    -- menu, page; fills the menu with the items of a page
    set_page = {0x413DD0, "void (__thiscall *)(mhk2_menu *, int)", "6A FF 68 82 71 58 00"},
    -- menu, seconds; the input for the page that is shown
    update_menu = {0x414930, "int (__thiscall *)(mhk2_menu *, float)", "6A FF 68 F6 71 58 00"},
    -- menu, seconds; moves the selection with up, down and the mouse
    navigate = {0x4117D0, "void (__thiscall *)(mhk2_menu *, float)", "6A FF 68 50 6F 58 00"},
    -- menu, number of the kart; puts the time and the name that the player typed into the high scores of time trials
    add_high_score = {0x412AE0, "void (__thiscall *)(mhk2_menu *, int)", "83 EC 14 53 55 56 57"},
    -- menu; draws the items of the page
    draw_items = {0x412620, "void (__thiscall *)(mhk2_menu *)", "6A FF 68 E0 6F 58 00"},
    -- menu + 0x130
    clear_items = {0x4077E0, "void (__thiscall *)(void *)", "53 8B D9 56 8B 73 04"},
    -- menu, text, y; returns a new button in the middle
    add_button = {0x413C00, "mhk2_item *(__thiscall *)(mhk2_menu *, const char *, int)", "6A FF 68 D0 70 58 00"},
    -- picture, place, part of the picture, color, 1
    draw_picture = {0x47BB50, "void (__cdecl *)(void *, const float *, const float *, float, float, float, float, int)",
                    "6A FF 68 FB DA 58 00"},
    -- hud; draws the numbers over the race for one player
    draw_hud = {0x418ED0, "void (__thiscall *)(mhk2_hud *)", "6A FF 68 04 78 58 00"},
    -- returns the object that draws all texts
    text_drawer = {0x4014E0, "mhk2_drawer *(__cdecl *)(void)", "6A FF 68 EB 5C 58 00"},
    -- drawer; save and restore the style
    save_style = {0x48E570, "void (__thiscall *)(mhk2_drawer *)", "8D 41 04 50 83 C1 24"},
    restore_style = {0x48CCF0, "void (__thiscall *)(mhk2_drawer *)", "53 8B D9 56 8B 73 2C"},
    -- drawer, name of a font
    set_font = {0x48E760, "void (__thiscall *)(mhk2_drawer *, const char *)", "6A FF 68 58 EC 58 00"},
    -- drawer, text, x, y
    draw_text = {0x490820, "void (__thiscall *)(mhk2_drawer *, const char *, float, float)", "6A FF 68 08 EF 58 00"},
    -- drawer, result, text; returns the result with x, y, width and height
    measure_text = {0x4908F0, "float *(__thiscall *)(mhk2_drawer *, float *, const char *)", "6A FF 68 30 EF 58 00"},
    -- text, other text; copies the other text
    set_text = {0x4954D0, "void (__thiscall *)(mhk2_string *, const mhk2_string *)", "8B 44 24 04 6A FF 6A 00 50"},
    -- returns the object that plays all sounds
    sounds = {0x401390, "void *(__cdecl *)(void)", "6A FF 68 EB 5C 58 00"},
    -- sounds, name, 1; returns a sound or null
    find_sound = {0x488CA0, "void ***(__thiscall *)(void *, const char *, int)", "6A FF 68 30 E8 58 00"},
    -- "phantom record" or "phantom replay"; returns what writes down the drive of a time trial, or what plays it, or null
    recorder = {0x43B980, "mhk2_recorder *(__cdecl *)(const char *)", "6A FF 68 28 9A 58 00"},
    -- keyboard, word; whether the player has typed the word. Only a race asks, for its cheat "lap".
    has_typed = {0x45F350, "bool (__thiscall *)(void *, const char *)", "8B 44 24 04 53 56 57 8D 70 01"},
}

mhk2.items = {
    none = -1, rocket = 0, slime_ball = 1, siren = 2, shield = 3, black_hole = 4, fake_box = 5, x_field = 6, turbo = 7,
}
mhk2.item_names = {}
for name, id in pairs(mhk2.items) do mhk2.item_names[id] = name end

ffi.cdef [[
#pragma pack(push, 1)
/* A string of the C++ library. It has its text in itself if the capacity is 15. */
typedef struct { uint32_t _0; union { char text[16]; char *address; }; uint32_t length, capacity; } mhk2_string;
/* The rows are the forward, up and side axis and the position. Never write the fourth column, it has flags. */
typedef struct { float rows[4][4]; } mhk2_matrix;
typedef struct { float x, y, z, _; float turn_x, turn_y, turn_z, _2; } mhk2_velocity;
typedef struct { struct { uint8_t _0[0x10]; struct { mhk2_matrix *matrices; void *_4; mhk2_velocity *velocities; } *arrays; } *pool;
                 int32_t index; float offset[3]; } mhk2_body;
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
    float progress;                /* how often the kart was at the start of the path, and the part of the path since then */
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
    int32_t phase;                     /* 0 flight over the track, 1 countdown, 2 race, 3 leaves, 4 finished, 5 result pages */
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

local function pointer(ctype, address)
    local slot = ffi.cast(ctype .. " **", address)
    return function()
        if slot[0] ~= nil then return slot[0] end
    end
end

mhk2.car_manager = pointer("mhk2_car_manager", 0x5E8520)
mhk2.parameters = pointer("mhk2_parameters", 0x5E84EC)
mhk2.settings = pointer("mhk2_settings", 0x5E8588)
mhk2.track = pointer("mhk2_track", 0x5E8500)

local program = pointer("void *", 0x5E851C)
function mhk2.menu()
    local p = program()
    if p and p[1] ~= nil then return p[1] end
end

-- What the program shows now is an object with the functions of its class.
local function program_state(class)
    local p = program()
    if p and p[1] ~= nil and ffi.cast("uint32_t *", p[1])[0] == class then return p[1] end
end
-- The menu is there before its pictures and fonts are loaded, so this waits until the menu says that it runs.
function mhk2.in_menu()
    local menu = program_state(0x595FA4)
    return menu ~= nil and ffi.cast("mhk2_menu *", menu).items ~= nil and ffi.cast("mhk2_menu *", menu).runs
end
function mhk2.race()
    local race = program_state(0x595D44)
    return race and ffi.cast("mhk2_race *", race)
end

mhk2.hud = pointer("mhk2_hud", 0x5E8528)

local messages = pointer("void", 0x5E84F0)
local message_id = idlemod.func(mhk2.symbols.message_id)
function mhk2.message(name) return message_id(messages(), name) end

-- The karts of the race that is running, the player's first.
function mhk2.cars()
    local list, manager = {}, mhk2.car_manager()
    if manager and manager.cars ~= nil then
        for i = 0, tonumber(manager.cars_end - manager.cars) - 1 do list[#list + 1] = manager.cars[i] end
    end
    return list
end

-- The karts that a person drives: one, or two with a split screen.
function mhk2.players()
    local list = {}
    for _, car in ipairs(mhk2.cars()) do
        if car.is_player ~= 0 then list[#list + 1] = car end
    end
    return list
end

mhk2.start_race = idlemod.func(mhk2.symbols.start_race)

-- The part of the parameters that a race changes. The names of the drivers in the middle are strings with an own
-- memory, if they are long. Those stay as they are.
local CHOICE, NAMES, RESULT, HIGH_SCORES = 0x10, 0xE4, 0x1A8, 0x234
function mhk2.save_parameters()
    local saved = ffi.new("uint8_t[?]", HIGH_SCORES)
    ffi.copy(saved, mhk2.parameters(), HIGH_SCORES)
    return saved
end
function mhk2.restore_parameters(saved)
    local parameters = ffi.cast("uint8_t *", mhk2.parameters())
    ffi.copy(parameters + CHOICE, saved + CHOICE, NAMES - CHOICE)
    ffi.copy(parameters + RESULT, saved + RESULT, HIGH_SCORES - RESULT)
    local now, before = ffi.cast("mhk2_string *", parameters + NAMES), ffi.cast("mhk2_string *", saved + NAMES)
    for i = 0, 6 do
        if now[i].capacity == 15 and before[i].capacity == 15 then now[i] = before[i] end
    end
end

mhk2.end_powerup = idlemod.func(mhk2.symbols.end_powerup)

-- Plays a sound of the game, such as "MENU_click".
local sounds, find_sound = idlemod.func(mhk2.symbols.sounds), idlemod.func(mhk2.symbols.find_sound)
function mhk2.play(name)
    local sound = find_sound(sounds(), name, 1)
    if sound ~= nil then ffi.cast("void (__thiscall *)(void *)", sound[0][0x28 / 4])(sound) end
end

-- The value of an action such as "menu select", 0 if it is not used.
local input, read_input = idlemod.func(mhk2.symbols.input), idlemod.func(mhk2.symbols.read_input)
function mhk2.read_input(action) return read_input(input(), action) end

-- Turns UTF-8 into a text of the game, which knows Windows-1252 and has tags like <br> and <scale 0.5>.
function mhk2.to_text(value)
    value = value:gsub("[\194-\244][\128-\191]*", function(letter)
        local first, second = letter:byte(1, 2)
        if #letter == 2 and first <= 195 then return string.char((first - 192) * 64 + second - 128) end
        return "?"
    end)
    return (value:gsub("[%z\1-\31\127-\159]", ""):gsub("<", "&lt;"):gsub(">", "&gt;"))
end

-- The way back for a text without tags.
function mhk2.from_text(value)
    local bytes = ffi.string(value.capacity == 15 and value.text or value.address, value.length)
    return (bytes:gsub("[\160-\255]", function(letter)
        local code = letter:byte()
        return string.char(192 + math.floor(code / 64), 128 + code % 64)
    end))
end

-- on_powerup(function(car, item) return other_item end): a kart uses its item
-- on_powerup_used(function(car, item) end): the same after all changes, just before the effect starts
-- mhk2.used_item is the item while the game starts its effect, and nil at any other time.
local powerup, powerup_used = idlemod.event(), idlemod.event()
mhk2.on_powerup, mhk2.on_powerup_used = powerup.add, powerup_used.add
local activate_powerup, silent = idlemod.func(mhk2.symbols.activate_powerup), false
idlemod.hook(mhk2.symbols.activate_powerup, function(original, car, item)
    if not silent then
        car = ffi.cast("mhk2_car *", car)
        item = powerup.fire(car, item)
        powerup_used.fire(car, item)
    end
    mhk2.used_item = item
    original(car, mhk2.used_item)
    mhk2.used_item = nil
end)

-- Starts the effect of an item for a kart. No script hears of it.
function mhk2.use_powerup(car, item)
    silent = true
    activate_powerup(car, item)
    silent = false
end

return mhk2

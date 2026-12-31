-- The engine of Moorhuhn Kart and Moorhuhn Kart Extra. Its objects have the same fields in both games, only the
-- addresses differ, so mhk.lua and mhk_1.lua pass theirs. Most names come from the parameters in Track.ini and
-- PowerUp.ini and from the class names in the exe.

local ffi = require "ffi"
local scale = require "games.scale"

ffi.cdef [[
#pragma pack(push, 1)
typedef struct { uint8_t _0[4]; char *text; uint32_t length, capacity; } mhk_string;
typedef struct { mhk_string text; uint8_t flags, _11[3]; mhk_string lower_case; } mhk_name;
typedef struct { uint8_t _0[0x5C]; mhk_string name; int32_t uses; } mhk_powerup;
typedef struct { uint8_t _0[4]; mhk_powerup **first, **last, **capacity; } mhk_powerups;
typedef struct { int32_t kind; float x, y, height; } mhk_position;   /* kind is 1 */
typedef struct { int32_t kind; float yaw; } mhk_rotation;             /* kind is 2, yaw in degrees, 0 looks to -y */
typedef struct mhk_entity mhk_entity;                                 /* what the game draws for an object */
typedef struct {
    void *_00[14];
    void (__thiscall *set_yaw)(mhk_entity *, const mhk_rotation *);
    void (__thiscall *set_position)(mhk_entity *, const mhk_position *);
    void *_40;
    void (__thiscall *get_position)(mhk_entity *, mhk_position *);
    void (__thiscall *get_yaw)(mhk_entity *, mhk_rotation *);
    void (__thiscall *animate)(mhk_entity *, const mhk_name *, float speed, int may_be_replaced);
    void (__thiscall *set_animation_frame)(mhk_entity *, int);
    void *_54;
    int (__thiscall *animation_frames)(mhk_entity *);
    void *_5C[2];
    void (__thiscall *stop_animation)(mhk_entity *);
    char (__thiscall *is_animating)(mhk_entity *);
} mhk_entity_class;
struct mhk_entity { mhk_entity_class *class_address; uint8_t _4[0x8C - 4]; mhk_name animation; };
typedef struct {
    int16_t number, _2;
    float left_x, left_y, right_x, right_y; /* its first line, and the one of the next piece is its last */
    int16_t next, _16[3];
    float distance;                /* from the start line */
} mhk_chunk;                       /* a piece of the road */
typedef struct {
    uint32_t class_address;
    uint8_t _4[0x34 - 4];
    float last_x, last_y;          /* karts collide on the whole way from here, and go back to here */
    uint8_t _3C[0x48 - 0x3C];
    mhk_entity *entity;
    uint8_t _4C[0x5C - 0x4C];
    int16_t hidden;                /* a counter: the object can be seen while it is 0 */
    uint8_t _5E[0x74 - 0x5E];
    void *level;
    uint8_t _78[0x88 - 0x78];
    mhk_chunk *chunk;
    int16_t lap_offset;
    uint8_t _8E[2];
    int32_t laps;                  /* started laps, with the offset */
    uint8_t _94[4];
    mhk_powerups picked, active;
    uint8_t _B8[0xDC - 0xB8];
    float acceleration, deceleration;
    float extra_acceleration;      /* of an item or a trap */
    uint8_t _E8[0xF8 - 0xE8];
    float maximum_speed, speed_factor;
    uint8_t _100[0x10C - 0x100];
    float maximum_turn;
    uint8_t _110[0x144 - 0x110];
    float push_x, push_y, spin;    /* after a collision */
    uint8_t _150[0x168 - 0x150];
    int32_t invincible;            /* a counter: nothing hits the kart while it is above 0 */
    float driving_time;            /* since the kart is on the road. Nothing hits it in the first 3 seconds. */
    uint8_t _170[0x1B0 - 0x170];
    float speed;                   /* from -1 to 1, a part of maximum_speed * speed_factor */
    float turn;                    /* from -1 to 1, a part of maximum_turn */
    int32_t state;                 /* 1 = drives, 2 = falls, 3 = goes back to the road, 4 = lands, 5 = an item controls it */
    mhk_name item_animation;       /* of an item, instead of the normal one */
} mhk_kart;
typedef struct {
    uint8_t _0[0x84];
    mhk_chunk **chunks, **chunks_end;
    uint8_t _8C[0xA4 - 0x8C];
    float length;                  /* of a lap */
} mhk_road;
typedef struct mhk_object_node { struct mhk_object_node *next, *previous; void *object; } mhk_object_node;
typedef struct {
    uint32_t class_address;
    uint8_t _4[0x48 - 4];
    mhk_entity *entity;
    uint8_t _4C[0x88 - 0x4C];
    mhk_name powerup;              /* what a kart gets that touches it */
} mhk_pickup;
/* A part of a menu or of the HUD, from Menu.ini or Overlay.ini. The picture has 800 * 600 units there. */
typedef struct {
    void *class_address;
    mhk_name name;
    uint8_t _28[0x78 - 0x28];
    int32_t left, top, right, bottom, depth;
    uint8_t visible, _8D[0x94 - 0x8D];
    mhk_string text;               /* this and the rest only exist in texts. [name] is a text of the overlay. */
    float scale;
    uint8_t _A8[4];
    uint32_t color, selected_color, pressed_color, current_color;
} mhk_element;
typedef struct mhk_element_node { struct mhk_element_node *smaller, *parent, *larger; mhk_string name; mhk_element *element; } mhk_element_node;
typedef struct { uint8_t _0[4]; mhk_element_node *none; } mhk_elements;
typedef struct { uint8_t _0[0x90]; mhk_elements elements; } mhk_overlay;
/* A kart of a recording in time trials, with one frame for about every tenth of a second. */
typedef struct {
    mhk_position position;
    mhk_rotation rotation;
    int16_t animation, animation_frame; /* numbers of the model */
    float time;                    /* seconds since the start */
} mhk_ghost_frame;
typedef struct { uint8_t _0[4]; mhk_ghost_frame *first, *last, *end; } mhk_ghost_frames;
typedef struct {
    uint32_t class_address;
    uint8_t _4[0x48 - 4];
    mhk_entity *entity;
    uint8_t _4C[0x258 - 0x4C];
    int32_t state;                 /* 4 = empty, 8 = records, 16 = is through, 32 = plays */
    mhk_ghost_frames frames;
} mhk_ghost;
/* The motions of a model and the part of an entity that leads to them. */
typedef struct { char name[32]; uint8_t _20[4]; int32_t frames; uint8_t _28[0x58 - 0x28]; } mhk_motion;
typedef struct { int32_t count; mhk_motion list[1]; } mhk_motions;
typedef struct {
    uint32_t class_address;
    uint8_t _4[0x68 - 4];
    int32_t state;                 /* 1 = loads, 2 = first picture, 3 = the lights before the start, 4 = race, 5 = menu, 8 = after the race */
    int32_t state_before_menu;
    uint8_t _70[4];
    uint8_t finished[2];           /* one for each player */
    uint8_t _76[0x94 - 0x76];
    mhk_ghost *ghost;              /* what a time trial is against, or null */
    mhk_kart *players[2];
    mhk_kart *replacements[2];     /* computer karts that drive on for the players after the finish */
    uint8_t _A8[0xB4 - 0xA8];
    mhk_road *road;
    mhk_overlay *overlay;          /* the HUD */
    uint8_t _BC[0xCC - 0xBC];
    mhk_overlay *restart_question;
    uint8_t _D0[0x11C - 0xD0];
    float start_time;              /* when the lights are over */
    uint8_t _120[4];
    float race_time;               /* when the race began */
    uint8_t _128[0x13C - 0x128];
    int32_t laps;
    uint8_t _140[0x154 - 0x140];
    mhk_object_node *pickups;      /* the end of a ring, without an object */
    uint8_t _158[0x160 - 0x158];
    mhk_kart **karts, **karts_end; /* the ones that others can hit */
} mhk_track;
typedef struct {
    uint32_t class_address;
    uint8_t _4[0x38 - 4];
    int32_t mode;                  /* 0 = time trial, 1 = duel, 2 and 3 = grand prix */
    int32_t ghost_mode;            /* 3 = the best run is saved in a file, 4 = it is not */
    uint8_t _40[0x5C - 0x40];
    float time, frame_time;        /* seconds */
    uint8_t _64[0x70 - 0x64];
    void *level;                   /* the menu or the track */
    uint8_t _74[0xB8 - 0x74];
    mhk_ghost *recording;          /* the last time trial, or null */
} mhk_application;
typedef struct {
    uint8_t _0[0x68];
    mhk_overlay *overlay;
    uint8_t _6C[0x130 - 0x6C];
    uint8_t orders;                /* 4 = start the track of the variable "Track" */
} mhk_menu;
#pragma pack(pop)
]]

-- The names of the items in PowerUp.ini.
local config_names = {
    rocket = "rakete", fireball = "feuerkugel", weight = "16t_gewicht", water_bomb = "wasserbombe", hammer = "holzhammer",
    gum = "kaugummi", hole = "wurfloch", spikes = "nagelbrett", sun = "sonne", turbo = "turbodose",
}

return function(title, symbols)
    local game = {name = title, symbols = symbols}
    game.items = {"rocket", "fireball", "weight", "water_bomb", "hammer", "gum", "hole", "spikes", "sun", "turbo"}

    -- The track that is running, or nil in the menus.
    function game.track()
        local level = idlemod.follow("mhk_track *", symbols.application, 0x70)
        if level and level[0] ~= nil and level[0].class_address == symbols.track_class then return level[0] end
    end

    -- The karts of the players who are still driving. The second one only exists in a duel.
    function game.players()
        local list, track = {}, game.track()
        for i = 0, track and 1 or -1 do
            if track.players[i] ~= nil and track.finished[i] == 0 then list[#list + 1] = track.players[i] end
        end
        return list
    end

    -- The functions that only multiplayer needs. Not every game has their addresses.
    game.functions = {}
    for name, symbol in pairs(symbols.functions or {}) do game.functions[name] = idlemod.func(symbol) end

    function game.application() return ffi.cast("mhk_application **", symbols.application)[0] end

    -- The menu if it is what runs now, or nil.
    function game.menu()
        local application, menu = game.application(), symbols.menu and ffi.cast("mhk_menu **", symbols.menu)[0]
        if application ~= nil and menu and menu ~= nil and application.level == ffi.cast("void *", menu) then
            return menu
        end
    end

    local make_name, pick_up = idlemod.func(symbols.make_name), idlemod.func(symbols.pick_up)
    local order = ffi.cast("int32_t *", symbols.item_order)
    local names = {}

    -- The game compares names without upper and lower case. Each text is only converted once.
    function game.to_name(text)
        if not names[text] then
            names[text] = ffi.new("mhk_name")
            make_name(names[text], text)
        end
        return names[text]
    end

    -- The text of a mhk_name or mhk_string of the game, in lower case.
    function game.text(name)
        local text = ffi.cast("mhk_string *", name)
        return text.text ~= nil and ffi.string(text.text, text.length):lower() or ""
    end

    -- Which of game.items a name such as "pickup:rakete" means, or nil.
    local items_by_config = {}
    for item, config in pairs(config_names) do items_by_config["pickup:" .. config] = item end
    function game.item_of(name) return items_by_config[game.text(name)] end

    -- Gives a kart one of game.items, like an item box does.
    function game.give(kart, item)
        -- With Randomize=true in PowerUp.ini the game replaces every item by a random one. 2 means false.
        local before = order[0]
        order[0] = 2
        pick_up(kart, game.to_name("pickup:" .. config_names[item]))
        order[0] = before
    end

    -- Items that a kart holds go back into its hands after a use until the uses are at 0.
    function game.set_uses(kart, uses)
        if kart.picked.first == nil then return end
        for i = 0, tonumber(kart.picked.last - kart.picked.first) - 1 do kart.picked.first[i].uses = uses end
    end

    -- Multiplies the top speed of a player's kart; player is its position in game.players().
    local scale_speed = scale()
    function game.set_speed(player, kart, factor) scale_speed(player, kart, "maximum_speed", factor) end

    return game
end

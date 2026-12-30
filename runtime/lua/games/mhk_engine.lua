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
typedef struct {
    uint32_t class_address;
    uint8_t _4[0x8C - 4];
    int16_t lap_offset;
    uint8_t _8E[2];
    int32_t laps;                  /* started laps, with the offset */
    uint8_t _94[4];
    mhk_powerups picked, active;
    uint8_t _B8[0xDC - 0xB8];
    float acceleration, deceleration;
    uint8_t _E4[0xF8 - 0xE4];
    float maximum_speed, speed_factor;
    uint8_t _100[0x168 - 0x100];
    int32_t invincible;            /* a counter: nothing hits the kart while it is above 0 */
    uint8_t _16C[0x1B0 - 0x16C];
    float speed;                   /* from -1 to 1, a part of maximum_speed * speed_factor */
} mhk_kart;
typedef struct {
    uint32_t class_address;
    uint8_t _4[0x68 - 4];
    int32_t state;                 /* 3 = the lights before the start, 4 = race */
    uint8_t _6C[8];
    uint8_t finished[2];           /* one for each player */
    uint8_t _76[0x98 - 0x76];
    mhk_kart *players[2];
    uint8_t _A0[0x13C - 0xA0];
    int32_t laps;
    uint8_t _140[0x160 - 0x140];
    mhk_kart **karts, **karts_end;
} mhk_track;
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

    local make_name, pick_up = idlemod.func(symbols.make_name), idlemod.func(symbols.pick_up)
    local order = ffi.cast("int32_t *", symbols.item_order)
    local names = {}

    -- Gives a kart one of game.items, like an item box does.
    function game.give(kart, item)
        if not names[item] then
            names[item] = ffi.new("mhk_name")
            make_name(names[item], "pickup:" .. config_names[item])
        end
        -- With Randomize=true in PowerUp.ini the game replaces every item by a random one. 2 means false.
        local before = order[0]
        order[0] = 2
        pick_up(kart, names[item])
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

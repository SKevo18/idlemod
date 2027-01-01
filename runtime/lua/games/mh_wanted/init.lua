-- Moorhuhn Wanted, XXL version.

local ffi = require "ffi"

local mhw = {name = "Moorhuhn Wanted"}

mhw.symbols = {
    -- queue, event; the game takes the events out of the queue in its next step
    push_event = {0x440B00, "void (__thiscall *)(void *, const int32_t *)", "56 8B F1 8B 46 10 8B 4E 0C"},
}

mhw.states = {initialize = 1, preload = 2, menu = 3, level_1 = 4, level_2 = 5, level_3 = 6, shoot_out = 7}
-- The names are from the log messages of the game. The levels are played in the order 2, 1, 3, shoot out.
mhw.events = {
    enter_menu = 3, start_level_1 = 4, start_level_2 = 5, start_level_3 = 6, continue_level_1 = 7, continue_level_3 = 8,
    continue_shoot_out = 9, start_shoot_out = 10, enable_level_1 = 13, enable_level_3 = 14, enable_shoot_out = 15,
}

ffi.cdef [[
#pragma pack(push, 1)
typedef struct {
    uint8_t _0[0xC];
    int32_t state;
    uint8_t _10[0x14 - 0x10];
    uint8_t events[0x14];
    uint8_t _28[0x6E - 0x28];
    uint8_t paused;
    uint8_t _6F;
    uint8_t level_1_open, level_2_open, level_3_open, shoot_out_open;
    uint8_t _74[0x88 - 0x74];
    int64_t clock_rate;     // clock ticks per second; the length of every step is divided by it
    uint8_t _90[0xAC - 0x90];
    int32_t start_score;    // the score when the level began
} mhw_game;
typedef struct {
    uint8_t _0[0x1C];
    int32_t bullets;
    uint8_t _20;
    uint8_t clock_runs;
    uint8_t _22[2];
    float level_time, time_left;
    uint8_t _2C[0x188 - 0x2C];
    int32_t hearts;
} mhw_level;
typedef struct { uint8_t _0[0x3C]; int32_t score, shown_score; } mhw_score;
typedef struct { uint8_t _0[0x394]; uint8_t show_debug_info; } mhw_hud;
#pragma pack(pop)
]]

function mhw.game() return restomod.follow("mhw_game", 0x541F70, 0) end
function mhw.score() return restomod.follow("mhw_score", 0x542044, 0) end
function mhw.hud() return restomod.follow("mhw_hud", 0x542064, 0) end

local levels = {[4] = 0x54200C, [5] = 0x542010, [6] = 0x542014, [7] = 0x542018}

-- The level that is being played.
function mhw.level()
    local game = mhw.game()
    local address = game and levels[game.state]
    return address and restomod.follow("mhw_level", address, 0x38)
end

local push_event = restomod.func(mhw.symbols.push_event)

-- Sends one of mhw.events. Returns false if the game has not started yet.
function mhw.send(event)
    local game = mhw.game()
    if not game or game.state < mhw.states.menu then return false end
    push_event(game.events, ffi.new("int32_t[1]", event))
    return true
end

return mhw

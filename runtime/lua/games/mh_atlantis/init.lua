-- Moorhuhn Atlantis.

local ffi = require "ffi"

local atlantis = {name = "Moorhuhn Atlantis"}

-- Speeds, factors and health are fixed-point numbers with 1000h for 1. The game makes 60 steps per second.
ffi.cdef [[
#pragma pack(push, 1)
typedef struct {
    int32_t lift;               // changes speed_y in every step of a jump, negative is up
    int32_t speed_factor;       // of an item that makes the chicken faster or slower
    int32_t speed_factor_time;
    int32_t speed_x, speed_y;
    uint8_t _14[0x24 - 0x14];
    int32_t jumps;              // since the chicken stood on the ground
    uint8_t _28[4];
    int32_t health, hurt_time, shield_time;
    uint8_t _38[4];
    int32_t checkpoint_x, checkpoint_y;
    uint8_t _44[0x8C - 0x44];
    int32_t lives, points, statues, keys;
    int32_t shots, harpoons, grenades;  // harpoons are the shots under water
    int32_t breath, time_left;          // in steps
    uint8_t _B0[0xE4 - 0xB0];
    int32_t in_bonus_level;
} mh_atlantis_player;
#pragma pack(pop)
]]

local function number(address) return ffi.cast("int32_t *", address) end

-- These are variables of the exe, so the pointers are always valid. The game fills the player when a level begins.
atlantis.player = ffi.cast("mh_atlantis_player **", 0x4540EC)[0]
atlantis.shield_time = number(0x454128)      -- how long a shield lasts
atlantis.first_lift = number(0x4540F0)       -- the lift at the begin of a jump
atlantis.max_jumps = number(0x454140)        -- 2 allows a second jump in the air
atlantis.max_jump_speed = number(0x454144)   -- a chicken that falls faster cannot jump
atlantis.level_done = number(0x64B554)       -- 1 leaves the level, and it counts as done if the chicken lives

return atlantis

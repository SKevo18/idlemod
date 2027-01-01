-- Schatzjäger 3 XXL.
local ffi = require "ffi"

ffi.cdef [[
#pragma pack(push, 1)
typedef struct {
    uint8_t _0[0xC];
    int32_t state;                 /* 7 = hit, 8 = dying, 9 = game over */
    uint8_t _10[0x14 - 0x10];
    float x, y;
    uint8_t _1C[0xC0 - 0x1C];
    int32_t lives, energy;         /* energy goes up to 4 */
    uint8_t _C8[0xE4 - 0xC8];
    float jump_speed, double_jump_speed;   /* negative, because y points down */
    uint8_t _EC[0xF8 - 0xEC];
    float running_speed;
    uint8_t _FC[0x108 - 0xFC];
    float shield_max;
    uint8_t _10C[0x114 - 0x10C];
    int32_t bullets;               /* up to 10 */
    int32_t keys;
    uint8_t _11C[0x138 - 0x11C];
    float shield;                  /* seconds that are left */
} schatz_player;
typedef struct {
    uint32_t class_address;
    uint8_t _4[4], loaded, _9[0xE0 - 9];
    schatz_player *player;
    uint8_t _E4[0xFA - 0xE4];
    uint8_t completed, game_over;  /* the level ends when one of them is 1 */
    uint8_t _FC[0x100 - 0xFC];
    float time_left;
    uint8_t _104[0x105 - 0x104];
    uint8_t leaving;               /* the end of the level has begun */
} schatz_game;
#pragma pack(pop)
]]

return require("engines.schatzjaeger")("Schatzjäger 3 XXL", {
    program = 0x50A228,
    game_class = 0x4C157C,
    parameters = 0x50A1E4,
    profile = 0x290,  -- the profile of the player in the parameters
    has_keys = true,
    add_bullets = {0x436E80, "void (__thiscall *)(void *, int)", "8B 41 0C 83 F8 09"},
    heal = {0x436300, "void (__thiscall *)(void *, int)", "8B 44 24 04 8B 91 C4 00 00 00"},
    add_life = {0x436EE0, "void (__thiscall *)(void *)", "56 6A 01 68"},
    shield = {0x436DF0, "void (__thiscall *)(void *)", "56 8B F1 8B 46 0C"},
    speedup = {0x436D30, "void (__thiscall *)(void *)", "8B 41 0C 83 F8 09"},
})

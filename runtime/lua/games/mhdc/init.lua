-- Moorhuhn Director's Cut.

local ffi = require "ffi"
local bytes = require "restomod.bytes"

local mhdc = {name = "Moorhuhn Director's Cut"}

-- Bits of `cheats`, from the commands "time" and "reload" of the game's own debug console.
mhdc.cheats = {stop_clock = 1, endless_ammo = 2}

ffi.cdef [[
#pragma pack(push, 1)
typedef struct {
    float x, y, z;
    uint8_t _C[0x1C - 0xC];
    float speed;                // per 1/100 of a second, negative to the left
    uint8_t _20[0x38 - 0x20];
    int32_t state;              // 0 is away, 1 is moving, 2 is dying
    uint8_t _3C[0x48 - 0x3C];
    void *update;               // the special targets of a level have their own function
} mhdc_target;
typedef struct {
    uint8_t _0[0x88];
    double time_rate;           // 1, or 0 while the game is paused
    uint8_t _90[0xE8 - 0x90];
    uint8_t is_paused;
    uint8_t _E9[0x108 - 0xE9];
    uint32_t cheats;
    uint8_t _10C[0x11C - 0x10C];
    void *level;                // null in the main menu
    uint8_t _120[0x150 - 0x120];
    mhdc_target **targets, **targets_end;
    uint8_t _158[4];
    int32_t wanted[3];          // how many targets of each kind the level still wants
    uint8_t _168[0xF54 - 0x168];
    int32_t score;
    int32_t score_before_level;
    int32_t loaded;             // shots until the next reload, 8 at most
    int32_t ammo;               // all shots that are left, with the loaded ones
    int32_t first_ammo, ammo_per_level;
    uint8_t _F6C[0xF84 - 0xF6C];
    uint8_t can_shoot;          // from the end of the countdown to the end of the level
} mhdc_game;
#pragma pack(pop)
]]

-- Nothing here hooks or calls a function, so this is the only check for another version of the game. It is an instruction
-- that reads the address below.
bytes.check(0x401643, "A1 80 7C 51 00", "game")
local current = ffi.cast("mhdc_game **", 0x517C80)

function mhdc.game()
    if current[0] ~= nil then return current[0] end
end

-- The game while a level is loaded.
function mhdc.level()
    local game = mhdc.game()
    if game and game.level ~= nil then return game end
end

-- The targets that walk and fly through the level.
function mhdc.targets()
    local list, game = {}, mhdc.level()
    if game and game.targets ~= nil then
        for i = 0, tonumber(game.targets_end - game.targets) - 1 do
            local target = game.targets[i]
            if target ~= nil and target.update == nil then list[#list + 1] = target end
        end
    end
    return list
end

return mhdc

-- Moorhuhn 2.
-- The exe has no symbols, so all names here come from reading its code. The DLLs of the engine are not needed.

local ffi = require "ffi"

local mh2 = {name = "Moorhuhn 2"}

mh2.symbols = {
    -- moves the targets; runs once per frame of a round
    move_targets = {0x402FA0, "void (__thiscall *)(void *)", "83 EC 34 55 57 8B F9"},
    -- looks which target a shot hits
    find_target = {0x407180, "void (__thiscall *)(void *)", "83 EC 20 53 55 56 8B F1"},
}

ffi.cdef [[
#pragma pack(push, 1)
typedef struct {
    float x, y;             /* on the screen */
    float world_x, world_y;
    int32_t layer;          /* of the landscape: chickens are 2 (close), 3 or 4 (far) */
    int32_t width, height;
    uint8_t _1C[8];
    int32_t kind;           /* 0 to 3 is a flying chicken, -1 is a free place in the list */
    uint8_t _28[0x10];
    int32_t points;
    int32_t _3C;
} mh2_target;
typedef struct {
    uint8_t _0[0x12C];
    float frame_time;       /* seconds */
    int32_t _130;
    float time;             /* that is left, in seconds */
    uint8_t _138[0x330 - 0x138];
    int32_t crosshair_x, crosshair_y;  /* its upper left corner; it has 32 x 32 pixels */
    uint8_t _338[0x744 - 0x338];
    int32_t score;
    uint8_t _748[0xD00 - 0x748];
    mh2_target targets[128];
    uint8_t _2D00[0x660C - 0x2D00];
    int32_t target;         /* number of the target that the shot hits, or -1 */
    int32_t next_shell, first_shell;  /* a full magazine goes from first_shell to 15 */
} mh2_program;
#pragma pack(pop)
]]

mh2.program = ffi.cast("mh2_program *", 0x479600)

local screen = ffi.cast("int32_t *", 0x488074)  -- in a round: 0 start, 1 end, 2 game, 3 boss screen
function mh2.in_round() return screen[0] == 2 end

-- The number of the flying chicken on the screen that is closest to the crosshair, or nil.
function mh2.nearest_chicken()
    local program, nearest, distance = mh2.program, nil, math.huge
    for i = 0, 127 do
        local t = program.targets[i]
        if t.kind >= 0 and t.kind <= 3 then
            local x, y = t.x + t.width / 2, t.y + t.height / 2
            local d = (x - program.crosshair_x - 16) ^ 2 + (y - program.crosshair_y - 16) ^ 2
            if x > 0 and x < 640 and d < distance then nearest, distance = i, d end
        end
    end
    return nearest
end

mh2.speed = 1  -- of the targets
restomod.hook(mh2.symbols.move_targets, function(original, this)
    local program = mh2.program
    local time = program.frame_time
    program.frame_time = time * mh2.speed
    original(this)
    program.frame_time = time
end)

-- on_miss(function() return target end): a shot hits nothing, but it can hit the target with this number instead
local miss = restomod.event()
mh2.on_miss = miss.add
restomod.hook(mh2.symbols.find_target, function(original, this)
    original(this)
    if mh2.program.target == -1 then mh2.program.target = miss.fire(nil, -1) end
end)

return mh2

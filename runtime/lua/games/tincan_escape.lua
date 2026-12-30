-- TINcan Escape.
--
-- The game is a board with turns: the robot takes a step, then every bot takes one or two. The board only knows the
-- rules, and the scene of the level shows its steps afterwards.

local ffi = require "ffi"

local tincan = {name = "TINcan Escape"}

ffi.cdef [[
#pragma pack(push, 1)
typedef struct {
    void *vtable;
    int32_t x, y;
    int32_t direction;       /* 1 up, 2 right, 4 down, 8 left */
    uint8_t dead;
    uint8_t _11[3];
    int32_t pause;           /* turns to wait */
} tincan_robot;
typedef struct {
    void *vtable;
    uint8_t _4[4];
    int32_t state;           /* 2 running, 3 lost, 4 won */
    int32_t bot_count;
    int32_t width, height;
    uint8_t _18[0x24 - 0x18];
    tincan_robot *player;
    tincan_robot **bots;
} tincan_board;
typedef struct {
    uint8_t _0[0x88];
    tincan_board *board;
    uint8_t _8C[0x120 - 0x8C];
    float fade;              /* 0 shows the level, 1 is black */
    uint8_t _124[0x174 - 0x124];
    void *fade_overlay;
    uint8_t _178[0x1BC - 0x178];
    uint8_t next_scene;      /* 1 fades out and loads the next scene */
} tincan_level;
typedef struct { uint8_t _0[4]; union { char text[16]; char *long_text; }; uint32_t length, capacity; } tincan_string;
typedef struct {
    uint8_t _0[0x18];
    void **states, **states_end;     /* the last one is on the screen */
    uint8_t _20[0x30 - 0x20];
    tincan_string *scenes, *scenes_end;     /* the lines of scenes.txt: levels and pictures of the story */
    uint8_t _38[0xCC - 0x38];
    int32_t next_scene;
    int32_t level;
} tincan_game;
#pragma pack(pop)
]]

local game = ffi.cast("tincan_game **", 0x460210)
local level = ffi.cast("tincan_level *", 0x460320)

-- The level that is on the screen and still open, or nil in menus, in the story and after the end of a level.
function tincan.level()
    local g = game[0]
    if g == nil or g.states == g.states_end or g.states_end[-1] ~= ffi.cast("void *", level) then return nil end
    if level.board == nil or level.board.state ~= 2 then return nil end
    return level
end

-- The position of a level in the list of scenes, or nil.
local function find_scene(number)
    local g = game[0]
    for i = 0, tonumber(g.scenes_end - g.scenes) - 1 do
        local line = g.scenes[i]
        local text = ffi.string(line.capacity < 16 and line.text or line.long_text, line.length)
        if tonumber(text:match("^(%d+)\t")) == number then return i end
    end
end

-- Leaves the level for the one with this number, or for the next scene without a number. Returns false if there is no
-- open level or no level with this number.
function tincan.go_to_level(number)
    local current = tincan.level()
    if not current then return false end
    if number then
        local scene = find_scene(number)
        if not scene then return false end
        game[0].next_scene = scene
    end
    -- The game does the same when the user leaves a level: it shows the black picture, and each frame makes it darker.
    current.fade = 0
    local show = ffi.cast("void (__thiscall **)(void *)", 0x450488)[0]     -- Ogre::Overlay::show
    show(current.fade_overlay)
    current.next_scene = 1
    return true
end

return tincan

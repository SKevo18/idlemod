-- Moorhuhn: Tiger and Chicken. The engine is in FledgeCore.dll, which exports its C++ classes.

local ffi = require "ffi"
local values = require "lib.values"

local tiger = {name = "Moorhuhn: Tiger and Chicken"}

ffi.cdef [[
void *__stdcall GetModuleHandleA(const char *name);
void *__stdcall GetProcAddress(void *module, const char *name);

typedef struct { uint8_t _0[0x14]; uint32_t name; uint8_t _18[0xC]; float speed; } tiger_clock;
typedef struct { uint8_t _0[0xC]; uint32_t count; uint8_t _10[4]; tiger_clock *clocks[1]; } tiger_clock_manager;
typedef struct { void *component, *reference; } tiger_component;
typedef struct { uint8_t _0[0x60]; tiger_component *components, *components_end; } tiger_object;
typedef struct {
    uint8_t _0[0x4C];
    int32_t attribute_points, skill_points;     // points that the player can still spend
    uint8_t _54[0x6C - 0x54];
    float health, mana;                         // from 0 to 1, the game calls mana Chi
} tiger_stats;
typedef struct { uint8_t _0[0x140]; int32_t jumps; } tiger_actor;   // jumps since the player stood on the ground
typedef struct { uint8_t _0[0x38]; float money; } tiger_inventory;
]]

local engine = ffi.C.GetModuleHandleA("FledgeCore.dll")

-- The address of something that the engine exports.
local function export(name)
    if engine == nil then return nil end
    local address = ffi.C.GetProcAddress(engine, name)
    if address == nil then error("FledgeCore.dll has no " .. name) end
    return values.address(address)
end

-- Like restomod.patches, but for the code of the engine. The addresses are for a DLL at 0x10000000, where Windows does
-- not always load it. Without the engine the switch does nothing.
function tiger.engine_patches(list)
    if engine == nil then return function() end end
    local moved = {}
    for i, patch in ipairs(list) do
        moved[i] = {values.address(engine) + patch[1] - 0x10000000, patch[2], patch[3]}
    end
    return restomod.patches(moved)
end

local application = export "?ms_Singleton@?$Singleton@VApplication@Core@Fledge@@@Core@Fledge@@1PAVApplication@23@A"
local vtables = {
    tiger_stats = export "??_7CharacterStatsComponent@Core@Fledge@@6B@",
    tiger_actor = export "??_7ActorControllerComponent@Core@Fledge@@6BGameObjectComponent@12@@",
    tiger_inventory = export "??_7InventoryComponent@Core@Fledge@@6B@",
}

-- A number of the engine, or one without a use if there is no engine.
local function number(name)
    return engine ~= nil and ffi.cast("float *", export(name)) or ffi.new("float[1]")
end

tiger.jump_speed = number "?VerticalSpeedJump1@ActorControllerComponent@Core@Fledge@@2MA"
tiger.second_jump_speed = number "?VerticalSpeedJump2@ActorControllerComponent@Core@Fledge@@2MA"
-- The second jump is possible until this many seconds after the first one.
tiger.second_jump_end = number "?TimeWindowJump2End@ActorControllerComponent@Core@Fledge@@2MA"

-- The players that exist, one or two.
function tiger.players()
    local list = {}
    local slots = engine ~= nil and restomod.follow("tiger_object *", application, 0x4260, 0x2E0)
    for i = 0, slots and 1 or -1 do
        if slots[i] ~= nil then list[#list + 1] = slots[i] end
    end
    return list
end

local function component(object, ctype)
    local entry = object.components
    while entry ~= object.components_end do
        local found = entry.component
        if found ~= nil and ffi.cast("uint32_t *", found)[0] == vtables[ctype] then return ffi.cast(ctype .. " *", found) end
        entry = entry + 1
    end
end

-- Parts of a player, or nil.
function tiger.stats(player) return component(player, "tiger_stats") end
function tiger.actor(player) return component(player, "tiger_actor") end
function tiger.inventory(player) return component(player, "tiger_inventory") end

-- The clocks of the game by the hash of their name. The game clock drives the other two.
tiger.clocks = {
    game = 0x22E2545B,      -- DefaultGameClock
    player = 0x5D44B1EC,    -- DefaultPlayerClock
    others = 0x36A2AA21,    -- DefaultNonPlayerClock, for enemies and objects
}

function tiger.clock(name)
    local manager = engine ~= nil and restomod.follow("tiger_clock_manager", application, 0x4248, 0)
    for i = 0, manager and tonumber(manager.count) - 1 or -1 do
        if manager.clocks[i].name == tiger.clocks[name] then return manager.clocks[i] end
    end
end

return tiger

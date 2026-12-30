-- Moorhuhn: Das verbotene Schloss.
--
-- The game runs on the engine Shark3D, and its rules are scripts in the engine's own bytecode, the files
-- *.s3d_perch_run in MH-DvS.pack. The members of the scripts have names, so mods find them without any addresses.

local ffi = require "ffi"

-- Windows can put this exe anywhere, so all addresses count from its start.
local base = idlemod.base

local dvs = {name = "Moorhuhn: Das verbotene Schloss"}

-- code, error handler, name, members, actor
local SCRIPT_FUNCTION = "void (__thiscall *)(void *, void *, void *, void *, void *)"

dvs.symbols = {
    -- run the functions initActor and finishActor of a script
    init_actor = {base + 0x2A7270, SCRIPT_FUNCTION, "83 EC 24 53 8B 5C 24 34 57"},
    finish_actor = {base + 0x2A74C0, SCRIPT_FUNCTION, "83 EC 24 53 8B 5C 24 34 57"},
}

ffi.cdef [[
#pragma pack(push, 1)
typedef struct { int32_t references, length; char text[1]; } dvs_string; // the text can be longer
typedef struct { void *data; int32_t count; } dvs_list;
typedef struct { void *methods; int32_t references; dvs_list list; } dvs_array;
// The members have ten types: int, float, string, object, actor, and an array of each.
typedef struct { uint8_t _0[0xC]; dvs_list names[10]; } dvs_member_names;
typedef struct { uint8_t _0[0x14]; dvs_list values[10]; dvs_member_names *names; } dvs_members;
typedef struct {
    uint8_t _0[0x40];
    dvs_member_names *names;
    uint8_t _44[0x70 - 0x44];
    int32_t size;
    uint8_t *bytes;
} dvs_code;
#pragma pack(pop)
]]

local TYPES = {[0] = "int32_t *", "float *", [7] = "dvs_array **"}

local function names_of(names, kind)
    local list = names.names[kind]
    return ffi.cast("dvs_string **", list.data), list.count
end

local Script = {}
Script.__index = Script

-- Returns a pointer to a member that is a number or an array of strings, or nil if the script does not have it.
function Script:member(name)
    local place = self.places[name]
    if place == nil then
        place = false
        for kind in pairs(TYPES) do
            local names, count = names_of(self.members.names, kind)
            for i = 0, count - 1 do
                if ffi.string(names[i].text, names[i].length) == name then place = {kind, i} end
            end
        end
        self.places[name] = place
    end
    return place and ffi.cast(TYPES[place[1]], self.members.values[place[1]].data) + place[2] or nil
end

-- Puts `new` into the bytecode with true and `old` with false. The code belongs to all scripts from the same file.
function Script:patch(offset, old, new, on)
    local function bytes(hex)
        return (hex:gsub("%x%x%s*", function(b) return string.char(tonumber(b:sub(1, 2), 16)) end))
    end
    old, new = bytes(old), bytes(new)
    local at = self.code.bytes + offset
    local have = offset + #old <= self.code.size and ffi.string(at, #old)
    if have ~= old and have ~= new then error("the script has other bytecode") end
    ffi.copy(at, on and new or old, #old)
end

-- The scripts that run now. The key is the name of the first int member, which tells them apart.
local running = {}

local kinds = {
    player = "m_healthSteps",       -- levelutil/perch/levelplayer, the chicken on foot
    mount = "m_isInvulnerable",     -- levelutil/perch/levelplayer_*, the frog, the turtle and the ram
    menu = "m_numOfSaveGames",      -- client/perch/rl_mhMenu, which also has the coins and lives
    profile = "m_levelCount",       -- client/perch/rl_mhProfile, one for each saved game
}

-- Returns a list of the scripts of a kind.
function dvs.scripts(kind)
    local list = {}
    for _, script in pairs(running[kinds[kind]] or {}) do list[#list + 1] = script end
    return list
end

-- on_script(function(script, kind) ... end): a script of one of the kinds has started
local started = idlemod.event()
dvs.on_script = started.add

local kind_of = {}
for kind, key in pairs(kinds) do kind_of[key] = kind end

local function key_of(code)
    if code.names == nil then return end
    local names, count = names_of(code.names, 0)
    return count > 0 and ffi.string(names[0].text, names[0].length) or nil
end

local function address_of(pointer) return tonumber(ffi.cast("uintptr_t", pointer)) end

idlemod.hook(dvs.symbols.init_actor, function(original, code, errors, name, members, actor)
    original(code, errors, name, members, actor)
    code = ffi.cast("dvs_code *", code)
    local key = members ~= nil and key_of(code)
    if not kind_of[key] then return end
    local script = setmetatable({code = code, members = ffi.cast("dvs_members *", members), places = {}}, Script)
    running[key] = running[key] or {}
    running[key][address_of(members)] = script
    started.fire(script, kind_of[key])
end)

idlemod.hook(dvs.symbols.finish_actor, function(original, code, errors, name, members, actor)
    for _, scripts in pairs(running) do scripts[address_of(members)] = nil end
    original(code, errors, name, members, actor)
end)

-- The main loop multiplies the time of the last two frames by 0.5 to get the average (fmul). Here it takes our own
-- number. The address of the 0.5 moves with the exe.
local time_factor = ffi.new("double[1]", 0.5)
local function hex(address)
    return (ffi.string(ffi.new("uint32_t[1]", address), 4):gsub(".", function(c) return ("%02X"):format(c:byte()) end))
end
local old = hex(ffi.cast("uint32_t *", base + 0x35C7)[0])
idlemod.patch(base + 0x35C5, "DC 0D" .. old, "DC 0D" .. hex(address_of(time_factor)))

-- 1 is the normal speed of the whole game.
function dvs.set_speed(speed) time_factor[0] = 0.5 * speed end

return dvs

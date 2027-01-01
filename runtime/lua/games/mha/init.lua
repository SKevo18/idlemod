-- Moorhuhn: Schatz des Pharao, XXL version.

local ffi = require "ffi"

local mha = {name = "Moorhuhn: Schatz des Pharao"}

mha.symbols = {
    -- inventory, kind of object (0 for items), item; returns 0 in the lowest byte if nothing changed
    take_item = {0x4174E0, "int (__thiscall *)(void *, int, int)", "8B 44 24 04 56 85 C0 57 8B F1"},
    drop_item = {0x4175A0, "int (__thiscall *)(void *, int, int)", "8B 44 24 04 56 85 C0 57 8B F1"},
    -- score, points; also changes the number on the screen
    set_score = {0x40FB40, "void (__thiscall *)(void *, int)", "8B 44 24 04 56 8B F1 50"},
}

-- The names of the items in the order of their numbers, which begin with 0. They are translated from mha.dat.
mha.items = {
    "gold", "poetry_album", "grail", "key_1", "cup", "pandoras_box", "burnt_parchment", "empty_parchment",
    "prophets_beard", "sandal", "lighter", "bottle", "map_1", "sunglasses", "forked_branch", "broom", "cannon",
    "cannon_fodder", "cat_in_a_sack", "bottomless_barrel", "grease_bowl", "wood_rasp", "soup_pot_1", "last_shirt",
    "pan", "whisk", "holy_sandal", "holy_straw_sack", "white_vest", "clean_stick", "dirty_stick", "pomegranate",
    "dirt_bag_1", "dirt_bag_2", "soup_pot_2", "liquorice_root", "soup_pot_3", "holy_chair", "ear_shell", "corns",
    "tooth_of_time_1", "sad_dumpling", "tooth_of_time_2", "hunger_cloth", "diamond_1", "diamond_2", "crank_1",
    "crank_2", "crank_3", "crank_4", "crank_5", "crank_6", "puzzle_solution", "glass_statue", "scarab", "scroll",
    "bandage", "socket_1", "socket_2", "coat", "trousers", "map_2", "map_3", "map_4", "key_2", "diamond_3",
    "golden_lamp", "lost_face", "pyramid",
}

ffi.cdef [[
#pragma pack(push, 1)
typedef struct { uint8_t _0[4]; uint8_t paused; uint8_t _5[3]; uint32_t last_tick, time; } mha_clock; // milliseconds
typedef struct { uint8_t _0[8]; int32_t points; } mha_score;
typedef struct { uint8_t _0[0x34]; uint8_t pressed; } mha_key; // the game clears `pressed` when it reacts to the key
#pragma pack(pop)
]]

function mha.clock() return restomod.follow("mha_clock", 0x58B660, 0) end
function mha.score() return restomod.follow("mha_score", 0x5052D8, 0) end
function mha.inventory() return restomod.follow("void", 0x5052E0, 0) end
function mha.room() return restomod.follow("void", 0x505458, 0) end
-- F12, which opens the cheats of the developers. The game only has this key with mha.enable_cheat_key.
function mha.cheat_key() return restomod.follow("mha_key", 0x503DAC, 0) end

local take_item, drop_item = restomod.func(mha.symbols.take_item), restomod.func(mha.symbols.drop_item)
local set_score = restomod.func(mha.symbols.set_score)

-- Puts an item, a number from 0, into the inventory. Returns false if there is no inventory yet.
function mha.take(item)
    local inventory = mha.inventory()
    if not inventory or not mha.room() then return false end
    take_item(inventory, 0, item)
    return true
end

function mha.drop(item)
    local inventory = mha.inventory()
    if not inventory or not mha.room() then return false end
    drop_item(inventory, 0, item)
    return true
end

function mha.set_score(points)
    local score = mha.score()
    if not score then return false end
    set_score(score, points)
    return true
end

-- Does the same as the hidden setting _fx_ in mhp.cfg, which adds F12 to the keys of the game. Only has an effect while
-- the scripts load, because the game sets up its keys when it starts.
function mha.enable_cheat_key() restomod.patch(0x4020E6, "74 44", "90 90") end

return mha

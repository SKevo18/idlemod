-- Moorhuhn: Fluch des Goldes. The engine is a newer version of the one of mha.

local ffi = require "ffi"

local mha2 = {name = "Moorhuhn: Fluch des Goldes"}

mha2.symbols = {
    -- inventory, kind of object (0 for items), item; return 0 in the lowest byte if nothing changed
    take_item = {0x463050, "int (__thiscall *)(void *, int, int)", "8B 44 24 04 56 85 C0 57 8B F1"},
    drop_item = {0x4631B0, "int (__thiscall *)(void *, int, int)", "56 57 8B 7C 24 10 8B F1 85 FF"},
}

-- The items by their numbers, false for numbers without an item. The names are translated from mha2.dat.
mha2.items = {
    [0] = "abacus", "apple", "wind_up_key", "banana", "crowbar", "chili", "cup", "diamond_1", "dagger",
    "dark_turnip", "iron_ball", "duck_flower", "fire_herb", "flint", "gloomy_leaf", "flame_root", "bottle",
    "tabasco", "empty_bottle", "label", "curse", "thick_air", "poultry_shears", "ghost_trap", "clock_weight_1",
    "clock_weight_2", "bag_of_gold", "green_noodles", "key_hook", "mallet", "wooden_stake_1", "log",
    "wood_splinter", "woodworms", "cannonball", "golden_goblet", "pebbles", "garlic", "coal_1", "coronation_cloak",
    "copper_wire", "rag_1", "rag_2", "magnifying_glass", "amulet", "mousetrap", "knife", "night_lupin", "paprika",
    "parchment_1", "parchment_2", "paintbrush", "umbrella", "red_thread", "saw", "chess_piece", "scissors", false,
    false, false, false, false, false, false, "bunch_of_keys", "sledgehammer", "grease", "liquor_bottle", "key",
    "loose_screw", "sulphur", "sword", "rope", "fuse", "signet_ring", "shovel_handle", "playing_card", "bomb",
    "spring", "saltpetre", "dust", "philosophers_stone", "pliers_1", "lighter", "tableware", "bat", "cloth",
    "clock_hand_1", "clock_hand_2", "urn", "soft_axe", "holy_water", "pliers_2", "ghost_sword", "time_machine",
    "note", "fuse_cord", "wooden_stake_2", "cherry", "charcoal", "coal_2", "chalk_1", "chalk_2", "silver_nails",
    "time_machine_with_diamond", false, "blowpipe", "gear_oil", "one_hole_drill", "dog_ear", "no_hole_flute",
    "one_hole_flute", "photo", "dentures", "lucky_mushroom", "comb", "sand", "sandal", "moaning_rag",
    "deck_of_cards", "box_of_sorrows", "dandelion", "diamond_2", "stone_in_a_board", "holy_stone", "map",
    "sack_puppet", false, "hat", "site_map",
}

ffi.cdef [[
#pragma pack(push, 1)
typedef struct { uint8_t _0[4]; uint8_t paused; uint8_t _5[3]; uint32_t last_tick, time; } mha2_clock; // milliseconds
typedef struct { uint8_t _0[0x34]; uint8_t pressed; uint8_t _35[7]; uint32_t pressed_at; } mha2_key;
typedef struct { uint8_t _0[0xCC]; void **items; } mha2_inventory; // an item that does not exist is NULL
#pragma pack(pop)
]]

function mha2.clock() return restomod.follow("mha2_clock", 0x5277E0, 0) end
function mha2.room() return restomod.follow("void", 0x527850, 0xC0, 0) end
function mha2.inventory() return restomod.follow("mha2_inventory", 0x527850, 0xF4, 0) end
-- F12, which opens the cheats of the developers. The game only has this key with mha2.enable_cheat_key.
function mha2.cheat_key() return restomod.follow("mha2_key", 0x527854, 0x610, 0) end

local item_count = ffi.cast("int32_t *", 0x527998)
local take_item, drop_item = restomod.func(mha2.symbols.take_item), restomod.func(mha2.symbols.drop_item)

local function change_item(change, item)
    local inventory = mha2.inventory()
    if not inventory or inventory.items == nil or not mha2.room() then return false end
    if item < item_count[0] and inventory.items[item] ~= nil then change(inventory, 0, item) end
    return true
end

-- Puts an item into the inventory. Returns false if there is no inventory yet.
function mha2.take(item) return change_item(take_item, item) end
function mha2.drop(item) return change_item(drop_item, item) end

-- Does a part of what the hidden setting _x_0 in mha2.cfg does, which adds F12 to the keys of the game. Only has an
-- effect while the scripts load, because the game sets up its keys when it starts.
function mha2.enable_cheat_key() restomod.patch(0x445E9C, "74 45", "90 90") end

return mha2

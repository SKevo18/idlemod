-- Moorhuhn Kart Extra XXL.
return require("games.mhk_engine")("Moorhuhn Kart Extra XXL", {
    application = 0x68F938,
    track_class = 0x589F44,
    item_order = 0x68EC84,
    -- name, text
    make_name = {0x401610, "void *(__thiscall *)(void *, const char *)", "8A 44 24 04 53 55 8B E9"},
    -- kart, name; returns the item, or nil if the kart cannot take it now
    pick_up = {0x414AD0, "void *(__thiscall *)(void *, void *)", "6A FF 68 C0 7D 57 00"},
})

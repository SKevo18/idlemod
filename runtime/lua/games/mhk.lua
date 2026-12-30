-- Moorhuhn Kart XXL.
return require("games.mhk_engine")("Moorhuhn Kart XXL", {
    application = 0x6A1E20,
    track_class = 0x594C10,
    item_order = 0x6A133C,
    -- name, text
    make_name = {0x401610, "void *(__thiscall *)(void *, const char *)", "8A 44 24 04 53 55 8B E9"},
    -- kart, name; returns the item, or nil if the kart cannot take it now
    pick_up = {0x414850, "void *(__thiscall *)(void *, void *)", "6A FF 68 80 2F 58 00"},
})

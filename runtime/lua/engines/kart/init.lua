-- The engine of Moorhuhn Kart and Moorhuhn Kart Extra. Only the addresses differ, so games/mhk and games/mhk_1 pass
-- theirs.

local ffi = require "ffi"
local scale = require "lib.scale"
require "engines.kart.types"

-- The names of the items in PowerUp.ini.
local config_names = {
    rocket = "rakete", fireball = "feuerkugel", weight = "16t_gewicht", water_bomb = "wasserbombe",
    hammer = "holzhammer", gum = "kaugummi", hole = "wurfloch", spikes = "nagelbrett", sun = "sonne",
    turbo = "turbodose",
}

-- Names and texts of the game.
local function add_names(game)
    local make_name = restomod.func(game.symbols.make_name)
    local names = {}

    -- The game compares names without upper and lower case. Each text is only converted once.
    function game.to_name(text)
        if not names[text] then
            names[text] = ffi.new("mhk_name")
            make_name(names[text], text)
        end
        return names[text]
    end

    -- The text of a mhk_name or mhk_string of the game, in lower case.
    function game.text(name)
        local text = ffi.cast("mhk_string *", name)
        return text.text ~= nil and ffi.string(text.text, text.length):lower() or ""
    end
end

-- game.items and what gives them to a kart.
local function add_items(game)
    game.items = {"rocket", "fireball", "weight", "water_bomb", "hammer", "gum", "hole", "spikes", "sun", "turbo"}

    local pick_up = restomod.func(game.symbols.pick_up)
    local order = ffi.cast("int32_t *", game.symbols.item_order)

    -- Which of game.items a name such as "pickup:rakete" means, or nil.
    local items_by_config = {}
    for item, config in pairs(config_names) do items_by_config["pickup:" .. config] = item end
    function game.item_of(name) return items_by_config[game.text(name)] end

    -- Gives a kart one of game.items, like an item box does.
    function game.give(kart, item)
        -- With Randomize=true in PowerUp.ini the game replaces every item by a random one. 2 means false.
        local before = order[0]
        order[0] = 2
        pick_up(kart, game.to_name("pickup:" .. config_names[item]))
        order[0] = before
    end

    -- Items that a kart holds go back into its hands after a use until the uses are at 0.
    function game.set_uses(kart, uses)
        if kart.picked.first == nil then return end
        for i = 0, tonumber(kart.picked.last - kart.picked.first) - 1 do kart.picked.first[i].uses = uses end
    end
end

return function(title, symbols)
    local game = {name = title, symbols = symbols}
    add_names(game)
    add_items(game)

    -- The track that is running, or nil in the menus.
    function game.track()
        local level = restomod.follow("mhk_track *", symbols.application, 0x70)
        if level and level[0] ~= nil and level[0].class_address == symbols.track_class then return level[0] end
    end

    -- The karts of the players who are still driving. The second one only exists in a duel.
    function game.players()
        local list, track = {}, game.track()
        for i = 0, track and 1 or -1 do
            if track.players[i] ~= nil and track.finished[i] == 0 then list[#list + 1] = track.players[i] end
        end
        return list
    end

    -- The functions that only multiplayer needs. Not every game has their addresses.
    game.functions = {}
    for name, symbol in pairs(symbols.functions or {}) do game.functions[name] = restomod.func(symbol) end

    function game.application() return ffi.cast("mhk_application **", symbols.application)[0] end

    -- The menu if it is what runs now, or nil.
    function game.menu()
        local application, menu = game.application(), symbols.menu and ffi.cast("mhk_menu **", symbols.menu)[0]
        if application ~= nil and menu and menu ~= nil and application.level == ffi.cast("void *", menu) then
            return menu
        end
    end

    -- Multiplies the top speed of the kart of a player, which is a position in game.players().
    local scale_speed = scale()
    function game.set_speed(player, kart, factor) scale_speed(player, kart, "maximum_speed", factor) end

    return game
end

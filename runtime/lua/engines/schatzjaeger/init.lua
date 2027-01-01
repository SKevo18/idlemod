-- What the three Schatzjäger games have in common. Their objects have the same fields at slightly different places, so
-- each game defines the types schatz_player and schatz_game itself and passes its addresses.

local scale = require "lib.scale"

return function(title, symbols)
    local game = {name = title, symbols = symbols}

    -- The level that is running, or nil in the menus and while the game loads.
    function game.level()
        local state = restomod.follow("schatz_game *", symbols.program, 4)
        if state and state[0] ~= nil and state[0].class_address == symbols.game_class and state[0].loaded ~= 0 then
            return state[0]
        end
    end

    -- The player, or nil if there is none or if he is dying.
    function game.player()
        local level = game.level()
        if level and level.player ~= nil and level.player.state < 8 then return level.player end
    end

    -- The number of the level that the game continues with. It belongs to the player's profile, which the game saves.
    function game.next_level()
        return restomod.follow("int32_t", symbols.parameters, symbols.profile, 0x70)
    end

    local add_bullets, heal = restomod.func(symbols.add_bullets), restomod.func(symbols.heal)
    local give = {
        bullets = function(player) add_bullets(player, 10) end,
        energy = function(player) heal(player, 4) end,
        life = restomod.func(symbols.add_life),
        shield = restomod.func(symbols.shield),
        speedup = restomod.func(symbols.speedup),
    }
    game.gifts = {"bullets", "energy", "life", "shield", "speedup"}
    if symbols.has_keys then
        game.gifts[#game.gifts + 1] = "key"
        function give.key(player) player.keys = player.keys + 1 end
    end

    -- Gives the player one of game.gifts, with the sound of the pickup if it has one.
    function game.give(player, gift) give[gift](player) end

    -- Multiplies a setting of the player, such as "running_speed".
    local scale_setting = scale()
    function game.scale(player, setting, factor) scale_setting(setting, player, setting, factor) end

    return game
end

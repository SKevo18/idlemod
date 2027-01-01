-- Races of Moorhuhn Kart 3 that a mod starts, with karts that somebody else drives or has driven. The game has such
-- karts only in its LAN mode, which needs a server of its own. So these are karts for the second keyboard in a normal
-- race. They get methods that say that nobody drives them here, and the controls of a LAN game. Online races and ghosts
-- share it.
--
-- A race is a table with these fields:
--
--   mode          one of races.modes
--   track, class  positions in the lists below, starting at 1
--   laps          number of laps
--   karts         number of the kart from 0 on -> {driver, kart, place, name, puppet}. The driver is a position too,
--                 the kart is a model from 0 to 7, the place is the one on the grid from 0 on, and the name can be nil.
--                 The player drives number 0, because the game shows it on the minimap and follows it with the camera.
--                 The others have a puppet, a table that belongs to the mod.
--   can_restart   whether the button "Rennen neu starten" loads the same race again
--   on_load(game), on_unload(game)        can be left out
--
-- races.start adds game, the race of the game while it is there, and puppets, number -> puppet. A puppet gets home, the
-- place on the grid. puppets.follow moves it, and is_out = true takes it out of sight.

local ffi = require "ffi"
local values = require "lib.values"
local mhk3 = require "games.mhk_3"
local puppets = require "games.mhk_3.races.puppets"
local symbols = mhk3.symbols

local races = {
    modes = {time_trial = 0, one_race = 1},
    WAITING = -1,                   -- start_state
    -- What the player reads, in the order of internal/multiplayer/games/mhk_3.json, which is also the one of the game
    drivers = {"Moorhuhn", "Affe", "Alien", "Kröt", "Pumpkin", "Tod"},
    tracks = {"Steinzeit", "Ägypten", "Rom", "Robin Hood", "Pirateninsel", "Wilder Westen", "Shlimalaya", "Ufo"},
}
local KEYBOARD, SECOND_KEYBOARD = 0, 1
local MOST_KARTS = 6

-- The game makes six karts for every race and one for a time trial. In a race of a mod it reads the number from here.
local kart_count = ffi.new("int32_t[1]", MOST_KARTS)
local set_kart_count = restomod.patches {
    {0x4AB072, "8B 57 28 F7 DA 1B D2 83 E2 05 42", "8B 15 " .. values.to_code(kart_count) .. " 0F 1F 44 00 00"},
}

local menu -- while it runs

-- What the settings were is all that a race changes. After this come the choices of the player in the menu.
local SAVED = ffi.offsetof("mhk3_settings", "_951")

-- The menu of the game if it can start a race now, otherwise nil.
function races.menu()
    if puppets.race or not menu or menu.page == nil or menu.page == menu.intro or menu.page == menu.lan then return end
    return menu
end

local leave_page = ffi.typeof("void (__thiscall *)(mhk3_page *)")

-- Only works while races.menu() gives one.
function races.start(race)
    local settings = menu.settings
    race.saved, race.puppets = ffi.string(settings, SAVED), {}
    settings.mode, settings.connection, settings.is_host = race.mode, 0, 1
    settings.track, settings.engine_class, settings.laps = race.track - 1, race.class - 1, race.laps
    local count = 0
    for number, kart in pairs(race.karts) do
        local player = settings.players[number]
        player.driver, player.kart, player.start_place = kart.driver - 1, kart.kart, kart.place
        if kart.name then
            ffi.fill(player.name, ffi.sizeof(player.name))
            ffi.copy(player.name, kart.name:sub(1, ffi.sizeof(player.name) - 1))
        end
        race.puppets[number] = kart.puppet
        count = count + 1
    end
    kart_count[0] = count
    set_kart_count(true)
    puppets.race = race
    ffi.cast(leave_page, menu.page.methods[3])(menu.page)
    menu.starts_race = 1
end

-- Ends the race in any phase and goes back to the menu.
function races.leave(race)
    race.is_over = true
    if race.game then race.game.is_over = 1 end
end

restomod.hook(symbols.run_menu, function(original, this)
    menu = this
    return original(this)
end)

restomod.hook(symbols.load_race, function(original, game, sounds, device, settings)
    menu = nil
    local race = puppets.race
    if not race then return original(game, sounds, device, settings) end
    for number, kart in pairs(race.karts) do
        settings.controls[number] = kart.puppet and SECOND_KEYBOARD or KEYBOARD
    end
    local result = original(game, sounds, device, settings)
    race.game = game
    for number, puppet in pairs(race.puppets) do puppets.make(puppet, game.karts[number], settings) end
    if race.is_over then game.is_over = 1 end
    if race.on_load then race.on_load(game) end
    return result
end)

restomod.hook(symbols.unload_race, function(original, game)
    local race = puppets.race
    if not race then return original(game) end
    local settings = game.settings
    if race.on_unload then race.on_unload(game) end
    for number, puppet in pairs(race.puppets) do puppets.release(puppet, game.karts[number]) end
    local starts_again = race.can_restart and settings.is_next ~= 0
    local result = original(game)
    race.game = nil
    if starts_again then return result end -- the game loads the race again now, without its menu
    ffi.copy(settings, race.saved, SAVED)
    set_kart_count(false)
    puppets.race = nil
    return result
end)

return races

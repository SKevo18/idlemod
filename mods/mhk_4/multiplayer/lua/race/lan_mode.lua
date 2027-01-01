-- An online race is a race of the game's LAN mode, whose network is never connected. This starts it and keeps it going.

local ffi = require "ffi"
local races = require "games.mhk_4.races"
local our = require "mod.session"
local hud = require "mod.race.hud"
local karts = require "mod.race.karts"
local mhk4 = restomod.game
local symbols = mhk4.symbols

local set_start_text = restomod.func(symbols.set_start_text)

-- The LAN mode leaves a race without a connection, and this is where the game looks for one.
local connected = ffi.cast("uint8_t *", 0x554330 + 0x14)

-- 0 while the game waits for its window
local is_awake = ffi.cast("uint8_t *", 0x552124)

local lan_mode = {}

local function before_update(game_race)
    connected[0] = 1
    -- The countdown starts when all karts are ready, and the player can only make his own ready.
    ffi.fill(game_race.ready, game_race.kart_count, our.session.released and 1 or 0)
    if our.session.picture == 1 then set_start_text(game_race.hud, 1, 0) end
    if our.session.leaving then game_race.result = 1 end
    for _, puppet in pairs(our.session.puppets) do puppet.shots = math.max(puppet.shots - 0.2, 0) end
end

function lan_mode.start(race)
    local drivers = {}
    for i, slot in ipairs(race.slots) do drivers[i] = {driver = slot.driver, is_player = slot.is_local} end
    our.session = {
        race = race, session = mhk4.sessions.lan, track = race.track, class = race.class, laps = race.laps,
        karts = drivers, place = karts.place, before_update = before_update, on_delete = hud.delete, is_solid = true,
        is_gone = function(slot) return race.slots[slot].left end,
        is_ranked = function(slot) return not race.slots[slot].left end,
    }
    races.start(our.session)
    for _, puppet in pairs(our.session.puppets) do puppet.animations, puppet.shots = 0, 0 end
end

-- The shared code shows the results, and a race with others is no record.
restomod.hook(symbols.show_results, function(original, game_race)
    return our.race() and 0 or original(game_race)
end)

-- The race of the others goes on without the window.
restomod.hook(symbols.window_procedure, function(original, window, message, w, l)
    local result = original(window, message, w, l)
    if our.race() then is_awake[0] = 1 end
    return result
end)

return lan_mode

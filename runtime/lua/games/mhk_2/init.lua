-- Moorhuhn Kart 2 XXL, German V1.0 of March 2004.

local ffi = require "ffi"
require "games.mhk_2.types"

local mhk2 = {name = "Moorhuhn Kart 2 XXL V1.0", symbols = require "games.mhk_2.symbols"}

mhk2.drivers = {"Moorhuhn", "Lesshuhn", "Moorfrosch", "Pumpkin", "Schneemann", "Kröt", "Hank"}
mhk2.tracks = {"Moorhuhn X", "Winter", "Insel", "Ägypten", "Fabrik", "Bergwerk", "Burg", "Sumpf"}
mhk2.laps = 3 -- the game ends every race at this lap
mhk2.modes = {time_trial = 0, championship = 1}
mhk2.phases = {flight = 0, countdown = 1, race = 2, leave = 3, finished = 4} -- of a race
mhk2.animations = {fell = 15, set_back = 20, spun = 24} -- of a driver
mhk2.items = {
    none = -1, rocket = 0, slime_ball = 1, siren = 2, shield = 3, black_hole = 4, fake_box = 5, x_field = 6, turbo = 7,
}
mhk2.item_names = {}
for name, id in pairs(mhk2.items) do mhk2.item_names[id] = name end

local function pointer(ctype, address)
    local slot = ffi.cast(ctype .. " **", address)
    return function()
        if slot[0] ~= nil then return slot[0] end
    end
end

mhk2.car_manager = pointer("mhk2_car_manager", 0x5E8520)
mhk2.parameters = pointer("mhk2_parameters", 0x5E84EC)
mhk2.settings = pointer("mhk2_settings", 0x5E8588)
mhk2.track = pointer("mhk2_track", 0x5E8500)

local program = pointer("void *", 0x5E851C)
function mhk2.menu()
    local p = program()
    if p and p[1] ~= nil then return p[1] end
end

-- What the program shows now is an object with the functions of its class.
local function program_state(class)
    local p = program()
    if p and p[1] ~= nil and ffi.cast("uint32_t *", p[1])[0] == class then return p[1] end
end
-- The menu is there before its pictures and fonts are loaded, so this waits until the menu says that it runs.
function mhk2.in_menu()
    local menu = program_state(0x595FA4)
    return menu ~= nil and ffi.cast("mhk2_menu *", menu).items ~= nil and ffi.cast("mhk2_menu *", menu).runs
end
function mhk2.race()
    local race = program_state(0x595D44)
    return race and ffi.cast("mhk2_race *", race)
end

mhk2.hud = pointer("mhk2_hud", 0x5E8528)

local messages = pointer("void", 0x5E84F0)
local message_id = restomod.func(mhk2.symbols.message_id)
function mhk2.message(name) return message_id(messages(), name) end

-- The karts of the race that is running, the player's first.
function mhk2.cars()
    local list, manager = {}, mhk2.car_manager()
    if manager and manager.cars ~= nil then
        for i = 0, tonumber(manager.cars_end - manager.cars) - 1 do list[#list + 1] = manager.cars[i] end
    end
    return list
end

-- The karts that a person drives: one, or two with a split screen.
function mhk2.players()
    local list = {}
    for _, car in ipairs(mhk2.cars()) do
        if car.is_player ~= 0 then list[#list + 1] = car end
    end
    return list
end

mhk2.start_race = restomod.func(mhk2.symbols.start_race)

-- The part of the parameters that a race changes. The names of the drivers in the middle are strings with an own
-- memory, if they are long. Those stay as they are.
local CHOICE, NAMES, RESULT, HIGH_SCORES = 0x10, 0xE4, 0x1A8, 0x234
function mhk2.save_parameters()
    local saved = ffi.new("uint8_t[?]", HIGH_SCORES)
    ffi.copy(saved, mhk2.parameters(), HIGH_SCORES)
    return saved
end
function mhk2.restore_parameters(saved)
    local parameters = ffi.cast("uint8_t *", mhk2.parameters())
    ffi.copy(parameters + CHOICE, saved + CHOICE, NAMES - CHOICE)
    ffi.copy(parameters + RESULT, saved + RESULT, HIGH_SCORES - RESULT)
    local now, before = ffi.cast("mhk2_string *", parameters + NAMES), ffi.cast("mhk2_string *", saved + NAMES)
    for i = 0, 6 do
        if now[i].capacity == 15 and before[i].capacity == 15 then now[i] = before[i] end
    end
end

mhk2.end_powerup = restomod.func(mhk2.symbols.end_powerup)

-- Plays a sound of the game, such as "MENU_click".
local sounds, find_sound = restomod.func(mhk2.symbols.sounds), restomod.func(mhk2.symbols.find_sound)
function mhk2.play(name)
    local sound = find_sound(sounds(), name, 1)
    if sound ~= nil then ffi.cast("void (__thiscall *)(void *)", sound[0][0x28 / 4])(sound) end
end

-- The value of an action such as "menu select", 0 if it is not used.
local input, read_input = restomod.func(mhk2.symbols.input), restomod.func(mhk2.symbols.read_input)
function mhk2.read_input(action) return read_input(input(), action) end

-- Turns UTF-8 into a text of the game, which knows Windows-1252 and has tags like <br> and <scale 0.5>.
function mhk2.to_text(value)
    value = value:gsub("[\194-\244][\128-\191]*", function(letter)
        local first, second = letter:byte(1, 2)
        if #letter == 2 and first <= 195 then return string.char((first - 192) * 64 + second - 128) end
        return "?"
    end)
    return (value:gsub("[%z\1-\31\127-\159]", ""):gsub("<", "&lt;"):gsub(">", "&gt;"))
end

-- The way back for a text without tags.
function mhk2.from_text(value)
    local bytes = ffi.string(value.capacity == 15 and value.text or value.address, value.length)
    return (bytes:gsub("[\160-\255]", function(letter)
        local code = letter:byte()
        return string.char(192 + math.floor(code / 64), 128 + code % 64)
    end))
end

-- on_powerup(function(car, item) return other_item end): a kart uses its item
-- on_powerup_used(function(car, item) end): the same after all changes, just before the effect starts
-- mhk2.used_item is the item while the game starts its effect, and nil at any other time.
local powerup, powerup_used = restomod.event(), restomod.event()
mhk2.on_powerup, mhk2.on_powerup_used = powerup.add, powerup_used.add
local activate_powerup, silent = restomod.func(mhk2.symbols.activate_powerup), false
restomod.hook(mhk2.symbols.activate_powerup, function(original, car, item)
    if not silent then
        car = ffi.cast("mhk2_car *", car)
        item = powerup.fire(car, item)
        powerup_used.fire(car, item)
    end
    mhk2.used_item = item
    original(car, mhk2.used_item)
    mhk2.used_item = nil
end)

-- Starts the effect of an item for a kart. No script hears of it.
function mhk2.use_powerup(car, item)
    silent = true
    activate_powerup(car, item)
    silent = false
end

return mhk2

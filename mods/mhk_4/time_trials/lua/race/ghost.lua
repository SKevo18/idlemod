-- The ghost is a kart of the game's LAN mode that follows a recording. It is half transparent and has a nametag.

local ffi = require "ffi"
local motion = require "online.motion"
local karts = require "games.mhk_4.races.karts"
local hud = require "games.mhk_4.ui.hud"
local our = require "mod.trial"
local mhk4 = restomod.game
local symbols = mhk4.symbols

local PLAYER, GHOST = our.PLAYER, our.GHOST
local TRANSPARENCY = 0.7
local LEVER = "D:\\Mhkart4/3dobjects_cars/hebel.lwo"
local KART_LENGTH = 2

local ghost = {}

-- Turns samples into states and their times. The rotation comes from a stranger and may be none at all.
function ghost.to_states(samples)
    local states, times = ffi.new("mp_state[?]", #samples), {}
    for i, sample in ipairs(samples) do
        local state = states[i - 1]
        state.x, state.y, state.z = sample.x, sample.y, sample.z
        state.vx, state.vy, state.vz = sample.vx, sample.vy, sample.vz
        local length = math.sqrt(sample.qx ^ 2 + sample.qy ^ 2 + sample.qz ^ 2 + sample.qw ^ 2)
        if length > 0.5 then
            state.qx, state.qy, state.qz, state.qw = sample.qx / length, sample.qy / length, sample.qz / length,
                                                     sample.qw / length
        else
            state.qw = 1
        end
        state.flags, times[i] = sample.steering, sample.time / 1000
    end
    return states, times
end

local shown = ffi.new("mp_state")

function ghost.place(kart)
    local trial = our.trial
    local states, times, clock = trial.states, trial.times, trial.clock
    while trial.next < #times and times[trial.next] <= clock do trial.next = trial.next + 1 end
    local a, b = states[trial.next - 2], states[trial.next - 1]
    local start, seconds = times[trial.next - 1], times[trial.next] - times[trial.next - 1]
    if clock <= start or motion.is_jump(a, b, seconds, KART_LENGTH) then
        ffi.copy(shown, a, ffi.sizeof(shown))
    else
        motion.interpolate(shown, a, b, math.min((clock - start) / seconds, 1), seconds)
    end
    karts.move(kart, shown, a.flags == 1, a.flags == 2)
end

local find_method = ffi.typeof("mhk4_object *(__thiscall *)(void *, const mhk4_string *, int, int)")

-- Finds the first, second or a later object that a scene has of a layer of a file.
local function find_object(scene, name, layer, place)
    return ffi.cast(find_method, ffi.cast("void ***", scene)[0][4])(scene, name, layer, place)
end

-- The driver is an object of the scene with the name of its file. With the same driver twice, the ghost has the second.
restomod.hook(symbols.create_kart, function(original, kart, renderer, scene, number, config, ...)
    local result = original(kart, renderer, scene, number, config, ...)
    local trial = our.trial
    if trial and not trial.is_over and number == GHOST - 1 then
        local name = ffi.cast("const mhk4_string *", ffi.cast("uint8_t *", config) + 0x70)
        local place = trial.karts[PLAYER].driver == trial.karts[GHOST].driver and 2 or 1
        trial.driver = find_object(scene, name, 0, place)
        -- The two parts of the gear lever have a material of their own and would stay solid.
        local lever = ffi.new("mhk4_string", {pointer = ffi.cast("char *", LEVER), size = #LEVER, capacity = #LEVER})
        for layer = 0, 1 do find_object(scene, lever, layer, GHOST).is_hidden = 1 end
    end
    return result
end)

-- Takes the kart and its driver out of the scene. The hook of draw_kart draws them.
function ghost.hide_parts(game_race)
    local trial = our.trial
    trial.parts = {}
    local kart = game_race.karts[GHOST - 1]
    for i = 0, 64 do
        if kart.shows_part[i] ~= 0 and kart.parts[i] ~= nil then
            kart.parts[i].is_hidden = 1
            trial.parts[#trial.parts + 1] = kart.parts[i]
        end
    end
    trial.driver.is_hidden = 1
    trial.parts[#trial.parts + 1] = trial.driver
end

local draw_method = ffi.typeof("void (__thiscall *)(mhk4_object *, double, void *)")

-- Draws an object at once.
local function draw_object(object, time, camera) ffi.cast(draw_method, object.methods[19])(object, time, camera) end

-- All karts share the materials of the kart, and the same drivers share theirs, so they are only transparent while this
-- draws the ghost. The original draws the body of the kart. What is transparent does not get into the depth buffer, and
-- the road would cover it if it came before the road, so the scene draws nothing of the ghost.
restomod.hook(symbols.draw_kart, function(original, kart, time, step, camera)
    if not our.race() or kart.number ~= GHOST - 1 then return original(kart, time, step, camera) end
    local last = kart.materials_end - kart.materials - 1
    for i = 0, last do kart.materials[i].transparency = TRANSPARENCY end
    original(kart, time, step, camera)
    for _, part in ipairs(our.trial.parts) do draw_object(part, time, camera) end
    for i = 0, last do kart.materials[i].transparency = 0 end
end)

local nametag -- {root, show}

function ghost.delete_nametag()
    if nametag then mhk4.gui.destroy(nametag.root) end
    nametag = nil
end

restomod.hook(symbols.draw_projectiles, function(original, list, time, step, camera)
    original(list, time, step, camera)
    local game_race = our.race()
    local trial = our.trial
    if not game_race or not trial.ghost then return end
    if not nametag then
        local root, build = hud.create("Ghosts_hud")
        nametag = {root = root, show = hud.nametags(root, build, 1)}
    end
    local x, y, distance
    if not trial.is_gone() then x, y, distance = karts.nametag(game_race.karts[GHOST - 1]) end
    nametag.show(x and {{text = trial.ghost.name, x = x, y = y, distance = distance}} or {})
end)

return ghost

-- Online races for Moorhuhn Kart 3. The LAN game of Moorhuhn Kart 3 has no computer drivers in the karts of the others:
-- each computer drives its own kart and shows the others where it is. This does the same with a normal race, in which
-- the karts of the others go where the shared code says (runtime/lua/games/mhk_3/races.lua). Their items are used here
-- once more with the function of the game, and every computer only looks for hits on its own kart.

local ffi = require "ffi"
local mp = require "online.multiplayer"
local races = require "games.mhk_3.races"
local gui = assert(loadfile(... .. "\\menu.lua"))()
local mhk3 = idlemod.game
local symbols, items = mhk3.symbols, mhk3.items

local WAITING, STEP = races.WAITING, races.STEP
local SPACE, PAUSE = 0x59, 0x39     -- in the input
local AWAY = -100                   -- the height of everything that is not in the world

-- What the owner of a kart adds to an mp_state
ffi.cdef [[
#pragma pack(push, 1)
typedef struct {
    float shadow;                   // height of the ground below the kart
    uint8_t things;                 // items of this kart that are in the world, one bit for each
    uint8_t prey;                   // the slot that its rocket flies to, or 0
    uint8_t section;                // of the track. The lap changes together with it.
} mhk3_extra;
#pragma pack(pop)
]]

local set_item, use_item, mute_race = mhk3.set_item, mhk3.use_item, mhk3.mute_race
local move_object = idlemod.func(symbols.move_object)
local set_animation, start_animation = idlemod.func(symbols.set_animation), idlemod.func(symbols.start_animation)
local press_kart, crush_kart = idlemod.func(symbols.press_kart), idlemod.func(symbols.crush_kart)
local explode = idlemod.func(symbols.explode)
local resume_clock = idlemod.func(symbols.resume_clock)
local hide_dot, hide_start_text = idlemod.func(symbols.hide_dot), idlemod.func(symbols.hide_start_text)

-- A window that is minimized stops the game. In a room this would also stop the connection.
local stay_awake = idlemod.patches {{0x4C3071, "C6 05 1C 6D 56 00 00", "0F 1F 80 00 00 00 00"}}

-- From start() until the race is unloaded: {race, run, puppets, game, ...}. The run is the race for races.start.
local session

-- The own kart is number 0, because the game shows it on the minimap and follows it with the camera.
local function number_of(slot)
    local own = session.race.local_slot
    return slot == own and 0 or slot < own and slot or slot - 1
end
local function slot_of(number)
    local own = session.race.local_slot
    return number == 0 and own or number < own and number or number + 1
end

local function kart_of(slot) return session.game.karts[number_of(slot)] end

local set_place = ffi.typeof("void (__thiscall *)(void *, float, float, float, float, float, float, float, float, float)")
local play_sound = ffi.typeof("void (__thiscall *)(void *, int)")
local function play(kart, sound)
    local at, way = kart.position, kart.direction
    ffi.cast(set_place, sound.methods[11])(sound, at.x, at.y, at.z, way.x, way.y, way.z, 0, 0, 0)
    ffi.cast(play_sound, sound.methods[2])(sound, 0)
end

local vector_of = races.vector_of

-- Items that stay in the world, with their bit in mhk3_extra.things. The owner knows best whether they are still there.
local things = {
    {is_live = function(kart) return kart.mine.y ~= AWAY or kart.mine_delay ~= -1 end,
     clear = function(kart)
         kart.mine_delay = -1
         kart.mine = vector_of(0, AWAY, 0)
         move_object(kart.mine_object, kart.mine)
     end},
    {is_live = function(kart) return kart.magnet.y ~= AWAY or kart.magnet_delay ~= -1 end,
     clear = function(kart)
         kart.magnet_delay = -1
         kart.magnet = vector_of(0, AWAY, 0)
         move_object(kart.magnet_object, kart.magnet)
     end},
    {is_live = function(kart) return kart.rocket_flies ~= 0 or kart.rocket_active ~= 0 end,
     clear = function(kart)
         kart.rocket_flies, kart.rocket_active, kart.rocket_target, kart.rocket_delay = 0, 0, -1, -1
     end},
    {is_live = function(kart) return kart.froster_time ~= 0 end,
     clear = function(kart)
         kart.froster_time = 0
         kart.froster = vector_of(0, AWAY, 0)
     end},
    {is_live = function(kart) return kart.shrinker_time ~= 0 end,
     clear = function(kart)
         kart.shrinker_time = 0
         kart.shrinker = vector_of(0, AWAY, 0)
     end},
    {is_live = function(kart) return kart.shield_time ~= 0 end,
     clear = function(kart) kart.shield_time = math.min(kart.shield_time, STEP / 2) end},
}
local mine, rocket = things[1], things[3]
local shots = {froster = things[4], shrinker = things[5]} -- by the effect of their hit
local LATE = 1.5  -- seconds that a thing may be here before its owner says that it is there
local GONE = 0.3  -- seconds that it stays when it is not there any more, because it may still hit the own kart

local function has_bit(value, index) return bit.band(value, bit.lshift(1, index - 1)) ~= 0 end

local function crash(kart)
    kart.animation_step, kart.animation_time = 2, 1
    kart.driver_animation, kart.kart_animation = kart.crash_of_driver, kart.crash_of_kart
    play(kart, kart.explosion_sound)
    play(kart, kart.laugh_sound)
end

local function animate(kart, index)
    local animation = kart.kart_animations.list[index]
    set_animation(animation, 1)
    start_animation(animation, session.game.time)
end

-- What can happen to a kart, with the field that is not 0 while it lasts. `show` does it to the kart of somebody else,
-- as the game does it to the own kart. `owner` is a field with the number of the kart that did it.
local effects = {
    mine = {field = "mine_time", owner = "mine_owner", show = function(kart, by)
        kart.mine_time = 1
        crash(kart)
        if by then
            kart.mine_owner = by.number
            mine.clear(by)
        end
    end},
    soap = {field = "slip_time", show = function(kart)
        kart.slip_time = 5
        animate(kart, kart.slipping)
    end},
    froster = {field = "frozen_time", show = function(kart)
        kart.frozen_time = 3
        animate(kart, kart.freezing)
        explode(kart, kart.position)
    end},
    shrinker = {field = "shrunk_time", show = function(kart)
        kart.shrunk_time = 10
        play(kart, kart.shrink_sound)
        explode(kart, kart.position)
    end},
    flash = {field = "blind_time", show = function(kart) play(kart, kart.flash_sound) end},
    magnet = {field = "held_time", owner = "magnet_owner", show = function(kart, by)
        if not by or by.magnet.y == AWAY then return end
        kart.held_time, kart.held_by, kart.magnet_owner = 2.7, by.magnet, by.number
    end},
    weight = {field = "weight_time", owner = "weight_owner", show = function(kart, by)
        kart.weight_time = 3
        if by then kart.weight_owner = by.number end
    end},
    stamper = {field = "pressed_time", show = function(kart) press_kart(kart) end},
    wall = {field = "crushed_time", show = function(kart) crush_kart(kart) end},
    fall = {field = "fall_time", show = function(kart) ffi.fill(kart.over_fall, 4, 1) end},
}

local adapter = {
    id = "mhk_3",
    drivers = races.drivers,
    tracks = races.tracks,
    language = "de",
    kart_length = races.KART_LENGTH,
}

function adapter.menu(view)
    stay_awake(view ~= nil and view.name ~= "home")
    gui.show_page(view)
end

function adapter.phase()
    if session then
        local game = session.game
        if session.is_over or not game then return "loading" end
        if game.start_state == WAITING then return "ready" end
        return game.karts[0].finished ~= 0 and "finished" or "racing"
    end
    return races.menu() and "menu" or "busy"
end

function adapter.start(race)
    session = {race = race, puppets = {}}
    local karts = {}
    for slot, info in ipairs(race.slots) do
        local number = number_of(slot)
        if not info.is_local then session.puppets[number] = {slot = slot, info = info, last_use = 0} end
        karts[number] = {driver = (info.driver - 1) % #races.drivers + 1, kart = slot - 1, place = slot - 1,
                         name = info.name, puppet = session.puppets[number]}
    end
    session.run = {
        mode = races.modes.one_race, track = race.track, class = race.class, laps = race.laps, karts = karts,
        on_load = function(game) session.game = game end,
    }
    stay_awake(true)
    races.start(session.run)
end

function adapter.go() session.is_released = true end

function adapter.leave()
    if not session then return end
    session.is_over = true
    races.leave(session.run)
end

function adapter.time() return session.game.karts[0].driven_time end

function adapter.read(race, state)
    local kart = session.game.karts[0]
    local shadow = races.read(kart, state, session.game)
    state.lap, state.item = kart.lap, kart.item
    state.progress = kart.lap + kart.section / 256

    local extra = ffi.cast("mhk3_extra *", state.extra)
    extra.shadow, extra.section = shadow, kart.section
    for i, thing in ipairs(things) do
        if thing.is_live(kart) then extra.things = extra.things + bit.lshift(1, i - 1) end
    end
    extra.prey = rocket.is_live(kart) and kart.rocket_target ~= -1 and slot_of(kart.rocket_target) or 0
end

-- A shot ends at the kart that it hits. Nobody says whose shot it was, so it is the nearest one.
local function end_shot(name, victim)
    local shot, nearest, least = shots[name], nil, nil
    for number = 0, session.game.kart_count - 1 do
        local kart = session.game.karts[number]
        local at, to = kart[name], victim.position
        local distance = (at.x - to.x) ^ 2 + (at.y - to.y) ^ 2 + (at.z - to.z) ^ 2
        if number ~= victim.number and shot.is_live(kart) and (not least or distance < least) then
            nearest, least = kart, distance
        end
    end
    if nearest then shot.clear(nearest) end
end

local usable = {}
for name, item in pairs(items) do usable[item] = name ~= "none" end

function adapter.receive(race, slot, kind, values)
    local kart = kart_of(slot)
    if session.game.start_state == WAITING or race.slots[slot].left then return end
    if kind == "use" and usable[values.item] then
        session.puppets[kart.number].last_use = session.game.time
        local shrunk = kart.shrunk_time
        kart.shrunk_time = 0 -- a kart that is small cannot use items
        set_item(kart, values.item)
        use_item(kart, session.game.time, STEP)
        kart.shrunk_time = shrunk
    elseif kind == "hit" and effects[values.effect] then
        effects[values.effect].show(kart, race.slots[values.by] and kart_of(values.by))
        if shots[values.effect] then end_shot(values.effect, kart) end
    elseif kind == "rocket" and race.slots[values.by] then
        rocket.clear(kart_of(values.by))
        explode(kart, kart.position)
        if values.crash then
            kart.rocket_time = 1
            crash(kart)
        end
    end
end

function adapter.nametag(race, slot)
    if session.game then return races.nametag(kart_of(slot).position) end
end

idlemod.hook(symbols.unload_race, function(original, game)
    local result = original(game)
    session = nil
    return result
end)

local function remove(puppet, kart)
    puppet.is_out = true
    for _, thing in ipairs(things) do thing.clear(kart) end
    kart.can_drive, kart.lap = 0, -1 -- not finished, because the game counts these karts for the places
    hide_dot(session.game.hud, kart.number)
end

local function update_things(puppet, kart, extra)
    local now = session.game.time
    for i, thing in ipairs(things) do
        if has_bit(extra.things, i) then
            puppet[i] = now
        elseif not thing.is_live(kart) then
            puppet[i] = nil
        elseif now - (puppet[i] or puppet.last_use) > (puppet[i] and GONE or LATE) then
            thing.clear(kart)
        end
    end
    local prey = session.race.slots[extra.prey] and number_of(extra.prey) or -1
    kart.rocket_prey, kart.rocket_target = prey, prey
end

-- The ground below a kart, or nil. A number that is not finite could crash LuaJIT, so this looks at the bits first.
local function height_of(state)
    if bit.band(ffi.cast("uint32_t *", state.extra)[0], 0x7F800000) == 0x7F800000 then return end
    return ffi.cast("mhk3_extra *", state.extra).shadow
end

local function update_puppet(puppet, kart)
    if puppet.is_out then return end
    if puppet.info.left then return remove(puppet, kart) end
    local state = session.race:state(puppet.slot)
    if not state then return end
    races.follow(puppet, state, height_of(state))
    update_things(puppet, kart, ffi.cast("mhk3_extra *", state.extra))
end

-- What happened to the own kart in this picture
local function send_hits(kart, before, rockets)
    for name, effect in pairs(effects) do
        if before[name] == 0 and kart[effect.field] ~= 0 then
            local by = effect.owner and kart[effect.owner] or -1
            session.race:send("hit", {effect = name, by = by >= 0 and slot_of(by) or 0})
            if shots[name] then end_shot(name, kart) end
        end
    end
    for number in pairs(rockets) do
        if session.game.karts[number].rocket_flies == 0 and kart.rocket_owner == number then
            session.race:send("rocket", {by = slot_of(number), crash = kart.rocket_time ~= 0})
        end
    end
end

idlemod.hook(symbols.run_race, function(original, game, input)
    if not session or session.game ~= game then return original(game, input) end
    if game.start_state == WAITING then input[SPACE] = session.is_released and 1 or 0 end
    input[PAUSE] = 0
    for number, puppet in pairs(session.puppets) do update_puppet(puppet, game.karts[number]) end

    local own, before, rockets = game.karts[0], {}, {}
    for name, effect in pairs(effects) do before[name] = own[effect.field] end
    for number = 0, game.kart_count - 1 do
        local kart = game.karts[number]
        if kart.rocket_flies ~= 0 and kart.rocket_target == 0 then rockets[number] = true end
    end
    local result = original(game, input)
    send_hits(own, before, rockets)

    if game.is_paused ~= 0 then -- by the menu that opens with Escape
        game.is_paused = 0
        resume_clock(game.clock)
        mute_race(game, false)
    end
    return result
end)

idlemod.hook(symbols.update_minimap, function(original, game)
    original(game)
    if session and session.game == game then hide_start_text(game.hud) end
end)

idlemod.hook(symbols.use_item, function(original, kart, time, seconds)
    local item = kart.item
    original(kart, time, seconds)
    if session and session.game and kart.number == 0 and item ~= items.none and kart.item == items.none then
        session.race:send("use", {item = item})
    end
end)

-- The owner of a kart counts its laps. The game compares the lap and the section for the ranks.
local function update_lap(puppet, kart)
    kart.is_on_line = 0
    local state = puppet.state
    if not state or puppet.is_out then return end
    kart.lap = math.max(-1, math.min(state.lap, session.race.laps))
    kart.section = ffi.cast("mhk3_extra *", state.extra).section
    if bit.band(state.flags, races.FINISHED) ~= 0 then kart.finished, kart.can_drive = 1, 0 end
end

idlemod.hook(symbols.count_laps, function(original, game)
    if session and session.game == game then
        for number, puppet in pairs(session.puppets) do update_lap(puppet, game.karts[number]) end
    end
    original(game)
    -- The game would show its results when everybody is through the finish.
    if session and session.game == game then game.is_decided = 0 end
end)

-- After the world and before the display, when the camera is the one of this picture.
idlemod.hook(symbols.draw_scene, function(original, scene, time, camera)
    original(scene, time, camera)
    if not session or not session.game or session.game.scene ~= scene then return end
    if not session.has_display then
        session.has_display = true
        gui.turn_off_restart(session.game)
    end
    gui.show_hud(session.game)
end)

mp.run(adapter)

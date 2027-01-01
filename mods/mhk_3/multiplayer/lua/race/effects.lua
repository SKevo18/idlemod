-- What the items of others, stampers, walls and gaps do to a kart.

local ffi = require "ffi"
local symbols = restomod.game.symbols
local session = require "mod.session"
local things = require "mod.race.things"

local set_animation, start_animation = restomod.func(symbols.set_animation), restomod.func(symbols.start_animation)
local press_kart, crush_kart = restomod.func(symbols.press_kart), restomod.func(symbols.crush_kart)
local explode = restomod.func(symbols.explode)

local set_place = ffi.typeof(
    "void (__thiscall *)(void *, float, float, float, float, float, float, float, float, float)")
local play_sound = ffi.typeof("void (__thiscall *)(void *, int)")
local function play(kart, sound)
    local at, way = kart.position, kart.direction
    ffi.cast(set_place, sound.methods[11])(sound, at.x, at.y, at.z, way.x, way.y, way.z, 0, 0, 0)
    ffi.cast(play_sound, sound.methods[2])(sound, 0)
end

local function crash(kart)
    kart.animation_step, kart.animation_time = 2, 1
    kart.driver_animation, kart.kart_animation = kart.crash_of_driver, kart.crash_of_kart
    play(kart, kart.explosion_sound)
    play(kart, kart.laugh_sound)
end

local function animate(kart, index)
    local animation = kart.kart_animations.list[index]
    set_animation(animation, 1)
    start_animation(animation, session.current.game.time)
end

-- By name, with the field that is not 0 while it lasts. `show` does it to the kart of somebody else, as the game does
-- it to the own kart. `owner` is a field with the number of the kart that did it.
local effects = {
    mine = {field = "mine_time", owner = "mine_owner", show = function(kart, by)
        kart.mine_time = 1
        crash(kart)
        if by then
            kart.mine_owner = by.number
            things.mine.clear(by)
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
        if not by or by.magnet.y == things.AWAY then return end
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

return {by_name = effects, crash = crash, explode = explode}

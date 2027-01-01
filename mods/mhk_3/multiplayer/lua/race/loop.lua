-- The way of an online race through the game, from picture to picture.

local mhk3 = restomod.game
local symbols = mhk3.symbols
local races = require "games.mhk_3.races"
local session = require "mod.session"
local hud = require "mod.race.hud"
local messages = require "mod.race.messages"
local others = require "mod.race.others"

local resume_clock, hide_start_text = restomod.func(symbols.resume_clock), restomod.func(symbols.hide_start_text)

local SPACE, PAUSE = 0x59, 0x39     -- in the input

restomod.hook(symbols.unload_race, function(original, game)
    local result = original(game)
    session.current = nil
    return result
end)

restomod.hook(symbols.run_race, function(original, game, input)
    local now = session.current
    if not now or now.game ~= game then return original(game, input) end
    if game.start_state == races.WAITING then input[SPACE] = now.is_released and 1 or 0 end
    input[PAUSE] = 0
    for number, puppet in pairs(now.puppets) do others.update(puppet, game.karts[number]) end

    local before, rockets = messages.look(game)
    local result = original(game, input)
    messages.send(game.karts[0], before, rockets)

    if game.is_paused ~= 0 then -- by the menu that opens with Escape
        game.is_paused = 0
        resume_clock(game.clock)
        mhk3.mute_race(game, false)
    end
    return result
end)

restomod.hook(symbols.update_minimap, function(original, game)
    original(game)
    if session.current and session.current.game == game then hide_start_text(game.hud) end
end)

-- After the world and before the display, when the camera is the one of this picture.
restomod.hook(symbols.draw_scene, function(original, scene, time, camera)
    original(scene, time, camera)
    local now = session.current
    if not now or not now.game or now.game.scene ~= scene then return end
    if not now.has_display then
        now.has_display = true
        hud.turn_off_restart(now.game)
    end
    hud.show(now.game)
end)

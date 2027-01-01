-- The karts of the other players. Their computers say where they are, what they have in the world and how far they are.

local values = require "lib.values"
local mhk3 = restomod.game
local symbols = mhk3.symbols
local driving = require "games.mhk_3.races.driving"
local puppets = require "games.mhk_3.races.puppets"
local session = require "mod.session"
local state_of = require "mod.race.state"
local things = require "mod.race.things"

local hide_dot = restomod.func(symbols.hide_dot)

local LATE = 1.5  -- seconds that a thing may be here before its owner says that it is there
local GONE = 0.3  -- seconds that it stays when it is not there any more, because it may still hit the own kart

local function has_bit(value, index) return bit.band(value, bit.lshift(1, index - 1)) ~= 0 end

local function remove(puppet, kart)
    puppet.is_out = true
    for _, thing in ipairs(things) do thing.clear(kart) end
    kart.can_drive, kart.lap = 0, -1 -- not finished, because the game counts these karts for the places
    hide_dot(session.current.game.hud, kart.number)
end

local function update_things(puppet, kart, extra)
    local now = session.current.game.time
    for i, thing in ipairs(things) do
        if has_bit(extra.things, i) then
            puppet[i] = now
        elseif not thing.is_live(kart) then
            puppet[i] = nil
        elseif now - (puppet[i] or puppet.last_use) > (puppet[i] and GONE or LATE) then
            thing.clear(kart)
        end
    end
    local prey = session.current.race.slots[extra.prey] and session.number_of(extra.prey) or -1
    kart.rocket_prey, kart.rocket_target = prey, prey
end

local function update_puppet(puppet, kart)
    if puppet.is_out then return end
    if puppet.info.left then return remove(puppet, kart) end
    local state = session.current.race:state(puppet.slot)
    if not state then return end
    puppets.follow(puppet, state, state_of.height_of(state))
    update_things(puppet, kart, state_of.extra_of(state))
end

-- The owner of a kart counts its laps. The game compares the lap and the section for the ranks.
local function update_lap(puppet, kart)
    kart.is_on_line = 0
    local state = puppet.state
    if not state or puppet.is_out then return end
    kart.lap = values.clamp(state.lap, -1, session.current.race.laps)
    kart.section = state_of.extra_of(state).section
    if bit.band(state.flags, driving.FINISHED) ~= 0 then kart.finished, kart.can_drive = 1, 0 end
end

restomod.hook(symbols.count_laps, function(original, game)
    if session.current and session.current.game == game then
        for number, puppet in pairs(session.current.puppets) do update_lap(puppet, game.karts[number]) end
    end
    original(game)
    -- The game would show its results when everybody is through the finish.
    if session.current and session.current.game == game then game.is_decided = 0 end
end)

return {update = update_puppet}

-- What the computers tell each other about a kart.

local ffi = require "ffi"
local values = require "lib.values"
local driving = require "games.mhk_3.races.driving"
local session = require "mod.session"
local things = require "mod.race.things"
require "online.motion" -- the type mp_state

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

local state = {}

-- Fills an mp_state from the own kart.
function state.read(race, out)
    local kart = session.current.game.karts[0]
    local shadow = driving.read(kart, out, session.current.game)
    out.lap, out.item = kart.lap, kart.item
    out.progress = kart.lap + kart.section / 256

    local extra = ffi.cast("mhk3_extra *", out.extra)
    extra.shadow, extra.section = shadow, kart.section
    for i, thing in ipairs(things) do
        if thing.is_live(kart) then extra.things = extra.things + bit.lshift(1, i - 1) end
    end
    extra.prey = things.rocket.is_live(kart) and kart.rocket_target ~= -1 and session.slot_of(kart.rocket_target) or 0
end

function state.extra_of(from) return ffi.cast("mhk3_extra *", from.extra) end

-- The ground below a kart, or nil
function state.height_of(from) return values.finite(from.extra + ffi.offsetof("mhk3_extra", "shadow")) end

return state

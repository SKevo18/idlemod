-- The models of the drops in the scene of a race.

local ffi = require "ffi"
local mhk3 = restomod.game
local kinds = require "mod.items"

local NETWORK = 2

-- The models have to be in the scene before the race starts. The game finds the objects of a kart by counting, so the
-- additional ones come after those of all karts. The shadow is the last object of a kart.
local scene, shadows = nil, 0
restomod.hook(mhk3.symbols.add_object, function(original, this, device, model, layer)
    local object = original(this, device, model, layer)
    if not ffi.string(model):find("kart_shadow", 1, true) then return object end
    shadows = shadows + 1
    local race = mhk3.last_race[0]
    if shadows < race.kart_count then return object end

    scene, shadows = this, 0
    for _, kind in ipairs(kinds) do
        while kind.drops[1] do table.remove(kind.drops) end
        kind.free = {}
        for _ = 1, race.settings.connection == NETWORK and 0 or kind.count do
            local drop, objects = ffi.new("mhk3_kart"), {}
            for i, file in ipairs(kind.models) do objects[i] = original(this, device, file, 0) end
            kind.init(drop, objects)
            kind.clear(drop)
            table.insert(kind.free, drop)
        end
    end
    return object
end)

local models = {}

-- The race that is running, if the drops are in its scene.
function models.running_race()
    local race = mhk3.race()
    if race and race.scene == scene then return race end
end

return models

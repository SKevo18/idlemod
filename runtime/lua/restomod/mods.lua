-- Loads the module of the game and then the mods.

local ffi = require "ffi"
local core = require "restomod.core"
local settings = require "restomod.settings"
local undo = require "restomod.undo"

-- Several mods can use the same module. It keeps its hooks even if the mod that needed it first fails later.
local load_module = require
function require(name)
    local ok, result = undo.run(load_module, name)
    if not ok then
        package.loaded[name] = nil -- the next mod that needs it gets the same error
        error(result, 0)
    end
    return result
end

-- Runs init.lua of a mod. The files of the mod have a require that also loads its other ones, and "mod.menu.home" is
-- lua\menu\home.lua. Two mods can have files with the same name. The table settings has the values of the mod.
local function run_mod(folder)
    local path = folder .. "\\lua\\?.lua;" .. folder .. "\\lua\\?\\init.lua"
    local loaded, environment = {}, {settings = settings.of(folder)}
    local function run(file, ...) return setfenv(assert(loadfile(file)), environment)(...) end
    function environment.require(name)
        local own = name:match("^mod%.(.+)")
        if not own then return require(name) end
        if loaded[own] == nil then
            loaded[own] = false -- for files that need each other
            loaded[own] = run(assert(package.searchpath(own, path)), name) or true
        end
        return loaded[own] or error(("%s needs itself"):format(name), 2)
    end
    setmetatable(environment, {__index = _G, __newindex = _G})
    run(folder .. "\\init.lua", folder)
end

local function load_undoable(name, load, ...)
    local ok, message = undo.run(load, ...)
    if not ok then restomod.log("error: %s not loaded: %s", name, message) end
    return ok
end

-- Addresses only hold for one exact exe. With another version of the game, the app says which game it is, and the
-- scripts are tried. Hooks and patches compare the bytes of the game first, so what does not fit ends with an error.
local index = require "games.index"
local id = index[core.sha256]
if not id then
    for _, known in pairs(index) do
        if known == settings.game then id = known end
    end
    if not id then
        restomod.log("error: no scripts for this exe (sha256 %s)", core.sha256)
        return
    end
    restomod.log("unknown version of %s (sha256 %s), its scripts may not work", id, core.sha256)
end
-- Only an exe with the flag DYNAMIC_BASE can be somewhere else, and the module of such a game uses restomod.base.
local header = core.base + ffi.cast("int32_t *", core.base + 0x3C)[0]
local movable = bit.band(ffi.cast("uint16_t *", header + 0x5E)[0], 0x40) ~= 0
if core.base ~= 0x400000 and not movable then
    restomod.log("error: no scripts, because the exe is loaded at 0x%X", core.base)
    return
end
if not load_undoable("game " .. id, function() restomod.game = require("games." .. id) end) then return end
restomod.log("game: %s", restomod.game.name)

for folder in core.mods:gmatch("[^;]+") do
    if load_undoable("mod " .. folder, run_mod, folder) then restomod.log("mod loaded: %s", folder) end
end

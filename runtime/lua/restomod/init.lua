-- The script API, which mods use as the global table restomod. runtime.c runs this file once, before the first instruction
-- of the game, with a table of C functions (log, hook, unhook, write, readable, time, and the ones of overlay.h and
-- net.h) and facts (base, sha256, lua_dir, data_dir, mods, settings).

local core = ...

-- Hooks are FFI callbacks, and LuaJIT cannot enter a callback from a compiled FFI call.
jit.off()

package.path = core.lua_dir .. "?.lua;" .. core.lua_dir .. "?\\init.lua"
package.loaded["restomod.core"] = core

restomod = {}

function restomod.log(format, ...)
    core.log(select("#", ...) > 0 and format:format(...) or format)
end

require "restomod.coroutines"
local memory, hooks = require "restomod.memory", require "restomod.hooks"
local picture, keyboard = require "restomod.picture", require "restomod.keyboard"
local network, storage = require "restomod.network", require "restomod.storage"

-- The address of the exe in the memory. Windows can load an exe with the flag DYNAMIC_BASE anywhere.
restomod.base = core.base
-- Seconds since some moment, for measuring.
restomod.time = core.time

restomod.patch, restomod.patches, restomod.follow = memory.patch, memory.patches, memory.follow
restomod.hook, restomod.func = hooks.hook, hooks.func
restomod.event = require "restomod.event"

restomod.on_frame, restomod.draw = picture.on_frame, picture.draw
restomod.screen, restomod.transforms = picture.screen, picture.transforms
restomod.screenshot = picture.screenshot
restomod.on_key, restomod.focus = keyboard.on_key, keyboard.focus
restomod.menu = require "restomod.console"

restomod.connect, restomod.http = network.connect, network.http
restomod.save, restomod.load = storage.save, storage.load

require "restomod.mods"

-- The script API, which mods use as the global table idlemod. runtime.c runs this file once, before the first instruction
-- of the game, with a table of C functions (log, hook, unhook, write, time, and the ones of overlay.h and net.h) and facts
-- (base, sha256, lua_dir, data_dir, mods).

local core = ...

-- Hooks are FFI callbacks, and LuaJIT cannot enter a callback from a compiled FFI call.
jit.off()

package.path = core.lua_dir .. "?.lua;" .. core.lua_dir .. "?\\init.lua"
package.loaded["idlemod.core"] = core

idlemod = {}

function idlemod.log(format, ...)
    core.log(select("#", ...) > 0 and format:format(...) or format)
end

require "idlemod.coroutines"
local memory, hooks = require "idlemod.memory", require "idlemod.hooks"
local picture, keyboard = require "idlemod.picture", require "idlemod.keyboard"
local network, storage = require "idlemod.network", require "idlemod.storage"

-- The address of the exe in the memory. Windows can load an exe with the flag DYNAMIC_BASE anywhere.
idlemod.base = core.base
-- Seconds since some moment, for measuring.
idlemod.time = core.time

idlemod.patch, idlemod.patches, idlemod.follow = memory.patch, memory.patches, memory.follow
idlemod.hook, idlemod.func = hooks.hook, hooks.func
idlemod.event = require "idlemod.event"

idlemod.on_frame, idlemod.draw = picture.on_frame, picture.draw
idlemod.screen, idlemod.transforms = picture.screen, picture.transforms
idlemod.screenshot = picture.screenshot
idlemod.on_key, idlemod.focus = keyboard.on_key, keyboard.focus
idlemod.menu = require "idlemod.console"

idlemod.connect, idlemod.http = network.connect, network.http
idlemod.save, idlemod.load = storage.save, storage.load

require "idlemod.mods"

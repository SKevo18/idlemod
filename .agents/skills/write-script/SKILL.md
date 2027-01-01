---
name: write-script
description: Writes or repairs the Lua script of a Restomod mod, with hooks, patches, cheats for the console and objects of the game. Use when a mod needs init.lua, when a rule of a game should change that is in no file, or when a script crashes the game or has an error in the log.
---

# Write a script

The [modding guide](../../../mods/README.md#scripts) lists all functions of `restomod` and explains larger scripts. This skill says which one to take and what often goes wrong. All paths here start at the root of the repository.

## An example

```lua
local mhk2, menu = restomod.game, restomod.menu

local endless = menu.toggle("endless_turbo", "Your turbo never ends")

-- The opponents use the same function, so this asks whose kart it is.
restomod.hook(mhk2.symbols.update_car, function(original, car, seconds)
    local time = car.active_item_time
    original(car, seconds)
    if endless.on and car.is_player ~= 0 and car.active_item == mhk2.items.turbo then
        car.active_item_time = time
    end
end)
```

`mhk2.symbols` and the fields of `car` come from `runtime/lua/games/mhk_2`. If something is missing there, find it with the skill `inspect-game`.

## Choose the function

| What you want | What to use |
| --- | --- |
| Change a constant or leave out some instructions | `restomod.patch`, or `restomod.patches` for a switch |
| Change what a function does, or know when it runs | `restomod.hook` |
| Look at something in each picture | `restomod.on_frame` |
| Make a value of an object larger or smaller | `lib.scale`, so the normal value is not lost |
| Let the player turn it on | `restomod.menu` for a cheat, `config.json` for a setting |

Public races and leaderboards refuse a player who uses cheats from `restomod.menu` or has changed the values of a mod with `unfair`. They cannot see any other help, so a script that makes the player better needs one of these 2 ways.

## Objects of the game

- In a menu there is no race and no level, so the functions of `restomod.game` return `nil` or an empty list. Check that each time.
- Do not keep a pointer to an object longer than a call or a picture. The game frees it with the level or the race.
- Look at how the game itself moves, copies or resets an object before you do it. In Kart 2, a script once moved a contact of the physics to another place in its list, together with a pointer that belonged to the old place. The game keeps that pointer when it does the same. After a while, all karts and boxes started to jump.
- A switch that is turned off has to leave the game as it was. `restomod.patches` does that by itself, a changed field does not.

## Hooks and patches

- The old and the new bytes of a patch have the same length. Fill up with `90`, and never begin or end in the middle of an instruction.
- If a hook or a handler fails once, it is off until the next start of the game. The log has one line about it.
- A hook only runs on the main thread. Calls from other threads, such as the one for music, go to the original function.
- Several mods can hook the same function, and the last one runs first. Always call `original`, unless the mod is about leaving it out.

## Lua and C types

- All mods share the names in `ffi.cdef`. A second `typedef` with the same name changes nothing and gives no error, and its fields are then wrong. Begin your names with the name of the mod.
- Memory from `ffi.new` is gone when no variable refers to it. Keep it in a local variable of the file as long as the game uses it.
- Never wait in a script, because the game waits too. `restomod.http` and `restomod.connect` give their answers later.
- The JIT compiler of LuaJIT is off, so a loop over thousands of things in each picture is slow.

Then check the script with the skill `test-mod`.

---
name: inspect-game
description: Finds out how a game works inside, in its data files, in its exe and in its memory while it runs. Use when the user asks where a game has a value or how a part of it works, or when a mod needs the address of a function or a variable.
---

# Look into a game

Start with the cheap ways, and stop when the question is answered. All paths here start at the root of the repository, and `<game>` is the ID from the [modding guide](../../../mods/README.md#games).

## What is already known

| Place | Content |
| --- | --- |
| `runtime/lua/games/<game>` | Functions with their address and C type, and the fields of objects |
| `runtime/lua/engines` | What several games have in common, such as Moorhuhn Kart and Moorhuhn Kart Extra |
| `mods/<game>` | Scripts that change something similar |
| `cheat_engine` | Cheat Engine tables for some of the kart games |

For Moorhuhn Kart 2, [mhk2-experiments](https://github.com/Markimk13/mhk2-experiments) has many more addresses.

## Data files

Many values are in text files in the archive of the game. Unpack it and search the folder:

```bash
go run ./cmd/restomod unpack mhk_2 "path/to/Moorhuhn Kart 2/data/mhk2-00.dat" unpacked/mhk_2
```

Git ignores the folder `unpacked`, because the original files of a game do not belong into the repository.

The kart games have these formats:

| Files | Format |
| --- | --- |
| `.dff`, `.anm`, `.bsp`, `.uva` and `.spl` in Kart 2 | RenderWare |
| `.lwo` and `.lws` in Kart 3 | LightWave |
| `.imageset`, `.font` and `.layout` in Kart 3 and Thunder | XML of CEGUI |
| `.scr`, `.prt`, `.mot` and `.ls` in Kart Extra | Plain text |

## The exe

The exes of all games with scripts are 32-bit x86 programs without a packer. They load at `0x400000`, so an address is the same at each start. Only Das verbotene Schloss can move, and its module counts from `restomod.base`. The engine of Tiger and Chicken is in `FledgeCore.dll`.

Check if you have access to [REA](https://github.com/morluto/rea), which decompiles programs and searches them for strings and references. If not, ask the user if you should install it.

These ways lead from something visible to the code:

- **Names of settings.** A name from a text file, such as `homing missile life time`, is also in the exe. The code that uses the name passes the address of the field along with it.
- **Names of classes.** Many exes contain the names of their C++ classes, such as `.?AVHomingMissile@@`. They lead to the table with the methods of the class.
- **Functions of other DLLs.** The calls of Direct3D are close to the code that draws, and the calls of FMOD to the code for sounds.
- **Known functions.** Look at what calls them and what they call.

## The running game

Some values are in no file. The test harness runs Lua inside a game that nobody sees or hears. It needs Wine and the output of `runtime/build.sh`, and the head of `runtime/test/harness.py` explains how to use it.

```bash
python3 runtime/test/harness.py start test "path/to/game.exe"
python3 runtime/test/harness.py lua test 'return scan("int32_t", 500)'
python3 runtime/test/harness.py lua test 'print(scan.again(450)) scan.list()'
python3 runtime/test/harness.py stop test
```

`scan` counts the places with a value. Change the value in the game, and `scan.again` keeps the places that have the new one. `runtime/test/remote/init.lua` has all functions, also for keys, the mouse and pictures. On Windows, Cheat Engine can search the memory too.

An object is somewhere else after each start, and often after each level or race. Search the exe for a fixed address with a pointer that leads to it, and use `restomod.follow`.

## Write it down

```lua
-- car, seconds
update_car = {0x4318F0, "void (__thiscall *)(mhk2_car *, float)", "6A FF 68 BA 91 58 00"},
```

- The runtime compares the first bytes before it changes anything. Take whole instructions, usually 7 to 12 bytes.
- Name the gaps in a struct after their offset, such as `uint8_t _24D[3]`. A wrong offset is then easy to see.
- Tell the user what you have seen in the code or in the running game, and what you only assume.

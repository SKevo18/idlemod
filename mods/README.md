# Mods

The app lists the mods in this folder and downloads the ones that a user chooses. Each game has a folder with its ID, and each mod is a folder in there. A new or changed mod shows up in the app as soon as it is in the branch `master`, without a new release of the app.

## Files of a mod

| File | Purpose |
| --- | --- |
| `README.md` | The title, the description in a quote and the author in a line that starts with `**Made by:**` |
| `source/` | Whole files that replace files of the game or add new ones, with the same paths as in the archive |
| `mod.gopatch` | Changes to single lines of text files |
| `config.json` | Values for `mod.gopatch`, which is then a [Go template](https://pkg.go.dev/text/template) |
| `init.lua` | A script that runs inside the game |

A mod needs a `README.md` and at least one of the others. Prefer `mod.gopatch` to whole text files, because then other mods can change the rest of the file.

```
@ + data/mk2/settings/karts/karts.txt 12 0 true
        "homing missile life time" 1500.000000
```

This replaces line 12. The [gopatch](https://github.com/SKevo18/gopatch) repository describes the format.

## Scripts

Scripts are in Lua and work with the exact version of a game for which the app knows the addresses. At the moment that is the German Moorhuhn Kart 2 V1.0. Mods that only change files work with every version.

```lua
local mhk2 = idlemod.game

mhk2.on_powerup(function(car, item)
    return mhk2.items.turbo
end)
```

Every game has these functions:

- `idlemod.log(format, ...)` writes a line into the log
- `idlemod.patch(address, old, new)` replaces bytes, if the old ones are there
- `idlemod.hook(symbol, replacement)` replaces a function of the game and passes the original one to the replacement
- `idlemod.func(symbol)` returns a function of the game to call it
- `idlemod.game` is the module of the game

A script that fails is taken back completely, and the game goes on without it. The app shows the error after the game ends.

[runtime/lua/games/mhk2.lua](../runtime/lua/games/mhk2.lua) has everything that is there for Moorhuhn Kart 2, such as `on_frame`, `on_powerup`, `cars` and `settings`.

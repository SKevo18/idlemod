# Mods

The app lists the mods in this folder and downloads the ones that a user chooses. Each game has a folder with its ID, and each mod is a folder in there. A new or changed mod shows up in the app as soon as it is in the branch `master`, without a new release of the app.

## Files of a mod

| File | Purpose |
| --- | --- |
| `README.md` | The title, the description in a quote, and the author and the category in lines that start with `**Made by:**` and `**Category:**`. The app shows all of it as rich text, but without raw HTML and pictures. |
| `icon.png` | A square picture, best with 128x128 pixels. Without one, the app shows a symbol for the category. |
| `source/` | Whole files that replace files of the game or add new ones, with the same paths as in the archive |
| `mod.gopatch` | Changes to single lines of text files |
| `config.json` | Settings that the user can change in the app, see [Settings](#settings) |
| `init.lua` | A script that runs inside the game |
| `lua/` | More files of the script, see [Larger scripts](#larger-scripts) |

The paths are the ones that `restomod-cli unpack` writes. Some games have more than one archive. Their paths start in the game folder, and an archive is like a folder with the name of its file:

| Game | Examples |
| --- | --- |
| Moorhuhn: Das verbotene Schloss | `source/MH-DvS.pack/characters/texture/kroet.tga`, `source/MH-DvS_language.pack/controller_config.txt` |
| Moorhuhn: Tiger and Chicken | `source/pkg/mine_a.zip/textures/arc_large_a_c.dds`, `source/audio/speech-german.fsb` |
| TINcan Escape | `source/media/packs/Textures.zip/0.dds`, `source/media/sfx/MUSIC_01lab.ogg` |

New files work inside of archives. Files outside of them, such as the music of TINcan Escape, can only be replaced.

The app has these categories: Online, Gameplay, Items, Cheats, Graphics, Sound, Language and Fixes. You can also use your own one. Mods without a category are under "Other".

A mod needs a `README.md` and something that changes the game. Prefer `mod.gopatch` to whole text files, because then other mods can change the rest of the file.

```
@ + data/mk2/settings/karts/karts.txt 12 0 true
        "homing missile life time" 1500.000000
```

This replaces line 12. The [gopatch](https://github.com/SKevo18/gopatch) repository describes the format, but some points are not as it says:

- With `false`, new lines go in front of the given line and not after it.
- Lines below a header with `-` are not ignored, so leave them out.
- There are no escapes with a backslash. A new line that has to start with `#` or `@` needs a space in front, and an empty one is a line with only a space.

## Settings

A mod with a `config.json` has settings in the app:

```json
{
  "unfair": true,
  "settings": [
    {"id": "missile_speed", "group": "Homing missile", "name": "Speed", "default": 70, "min": 10, "max": 600, "step": 10},
    {"id": "missile_ready", "group": "Homing missile", "name": "Ready at once", "default": false},
    {"id": "target", "name": "Target", "default": "near", "options": [{"value": "near", "name": "Nearest kart"}, {"value": "first", "name": "First kart"}]}
  ],
  "presets": [{"name": "Crazy", "values": {"missile_speed": 300, "missile_ready": true}}]
}
```

The default decides what a setting looks like. A number is a slider and needs `min`, `max` and `step`, `true` or `false` is a switch, and a text is a choice from `options`. An `id` has small letters, digits and `_`. These fields can be left out:

- `group` is the heading over the setting
- `hint` is a short explanation that shows as a tooltip
- `unit` shows after a number, such as `ms`
- `presets` change several settings at once. All others get their default.
- `unfair` is for mods that make the own kart better in races against others. With changed values, time trials do not count and public lobbies are closed.

The defaults have to be the values of the game, because a mod without changed values changes nothing. `mod.gopatch` is a [Go template](https://pkg.go.dev/text/template) for the values:

```
@ + data/mk2/settings/karts/karts.txt 10 0 true
        "homing missile speed" {{.missile_speed}}
@ + data/mk2/settings/karts/karts.txt 11 0 true
        "homing missile arm delay" {{if .missile_ready}}0{{else}}2{{end}}
```

`{{mul .mass 12.5}}` multiplies a setting with a number, for settings that are a factor. Only what differs from the result with the defaults gets into the game.

Scripts have the values in the table `settings`, such as `settings.missile_speed`.

To try values without the app, `restomod-cli packmod --settings <file>` takes a JSON file like `{"values": {"<mod>": {"missile_speed": 300}}}`, where `<mod>` is the name of the folder of the mod.

If the app cannot read the `config.json` of a mod, the reason is in the row of the mod.

## Scripts

Scripts are in Lua and use the addresses of one exact version of a game, see [runtime/lua/games/index.lua](../runtime/lua/games/index.lua). Mods that only change files work with more versions, but a line that they change can be different there.

With another version, the app shows a warning at each active mod, and the user can still start the game. The scripts are tried then. `restomod.hook`, `restomod.patch` and `restomod.func` compare the first bytes, so a script that does not fit ends with an error. A script that only reads or writes memory through a pointer has no such check and can crash the game.

```lua
local mhk2 = restomod.game

mhk2.on_powerup(function(car, item)
    return mhk2.items.turbo
end)
```

Every game has these functions:

- `restomod.log(format, ...)` writes a line into the log
- `restomod.on_frame(handler)` runs a function before the game shows a picture
- `restomod.patch(address, old, new)` replaces bytes, if the old ones are there
- `restomod.patches{{address, old, new}, ...}` returns a function that makes several of these changes with `true` and takes them back with `false`
- `restomod.hook(symbol, replacement)` replaces a function of the game and passes the original one to the replacement. Several mods can hook the same function.
- `restomod.func(symbol)` returns a function of the game to call it
- `restomod.follow(type, address, offset, ...)` follows pointers of the game and returns a pointer to the value, or `nil` if there is none at the moment
- `restomod.screenshot(path)` saves the next picture as a BMP file
- `restomod.draw.rectangle(x, y, width, height, color, bottom_color)` and `restomod.draw.text(x, y, text, size, bold, color)` draw on the next picture. Colors are `0xAARRGGBB`. `restomod.draw.text_width(text, size, bold)` measures a text, and `restomod.screen()` returns the size of the picture.
- `restomod.transforms()` returns the view and the projection of the last 3D scene, for games that give them to Direct3D
- `restomod.on_key(key, handler)` runs a function when the user presses a key, and `restomod.focus(handler)` takes the whole keyboard until `restomod.focus(nil)`. Several mods can use the same key.
- `restomod.http(method, url, body, handler)` asks a web server without making the game wait. `handler(status, body)` gets the answer later, or `handler(nil, problem)`.
- `restomod.connect(kind, host, port)` opens a `"tcp"` or `"udp"` connection that never makes the game wait
- `restomod.save(name, table)` and `restomod.load(name)` keep data between the starts of a game
- `restomod.time()` returns seconds for measuring
- `restomod.game` is the module of the game

A `symbol` is a table with the address, the C type and the first bytes of a function. A script that fails is taken back completely, and the game goes on without it. The app shows the error after the game ends.

[runtime/lua/games](../runtime/lua/games) has a folder for each game with everything that is known about it. Moorhuhn Kart 2 has the most, such as `on_powerup`, `cars` and `settings`.

### Larger scripts

A script with several topics has a file for each of them in the folder `lua`, and `init.lua` only puts them together:

```
mods/mhk_2/multiplayer/
    init.lua
    lua/menu/lobby.lua
    lua/race/items.lua
```

`require "mod.race.items"` loads `lua/race/items.lua` of the same mod, so the files of different mods can have the same name. Without `mod.`, `require` loads what all mods share:

| Folder in [runtime/lua](../runtime/lua) | Content |
| --- | --- |
| `restomod` | The functions of `restomod`, with a file for each topic |
| `lib` | Helpers that know no game, such as `lib.values` for numbers and pointers, `lib.geometry` for rotations and the way from the world into the picture, and `lib.scale` to change a value of a game object by a factor |
| `online` | Online races, ghosts, and what both need |
| `engines` | What several games have in common |
| `games` | A folder for each game with its ID. `restomod.game` is its `init.lua`, and `require "games.mhk_2.hud"` loads another file of it. |

What only one mod needs belongs to the mod. What several mods of a game need belongs to the folder of the game.

### The console

Scripts can add their own commands to a console, which opens with the key left of the 1. On some keyboards that is the key next to the left Shift. Up and Down choose a command, and Left and Right change its value. Enter uses it. It is also possible to type a command, such as `speed 2`. While the console is open, the game gets no key presses.

```lua
local menu = restomod.menu

local shield = menu.toggle("shield", "Nothing can hit you")
menu.toggle("free_shop", "Everything is free", restomod.patches{{0x4C47DC, "89 94 81 1C 08 00 00", "0F 1F 80 00 00 00 00"}})
menu.number("speed", "Speed of your kart", {min = 1, max = 5, step = 0.5}, function(value) end)
local walls = menu.mode("walls", "What the walls do", {"normal", "off", "bouncy"}, function(state) end)
menu.choice("item", "Give yourself an item", {"rocket", "turbo"}, function(name, position) end)
menu.action("win", "Win the race", function() end)

restomod.on_frame(function()
    if shield.on then end
end)
```

`menu.text(name, description, value, handler)` is a text that the user types after the name. A `mode` changes at once, and a `choice` only does something with Enter. `menu.print(format, ...)` writes into the console. The console also has the commands `help`, `clear` and `lua`, which runs a line of Lua in the game: `lua restomod.game.name`.

Every game has a mod with the ID `cheat_menu` that shows how this works.

### Online races

`require("online.multiplayer").run(adapter)` adds online races to a game. The adapter is a table with functions that start a race, read the own kart, place the others and show the lobby in the menus of the game. The head of [runtime/lua/online/multiplayer/init.lua](../runtime/lua/online/multiplayer/init.lua) describes it, and each mod with the ID `multiplayer` is an example. The server also needs the lists of tracks, drivers, laps and classes in [internal/multiplayer/games](../internal/multiplayer/games).

### Ghosts

`require("online.ghosts").run(adapter)` adds the leaderboards to the time trials of a game. The adapter starts a time trial, passes on what the game has recorded and shows the leaderboard in the menus of the game. The head of [runtime/lua/online/ghosts/init.lua](../runtime/lua/online/ghosts/init.lua) describes it, and each mod with the ID `time_trials` is an example. Recordings come from strangers, so the adapter declares its samples with limits, and [runtime/lua/online/ghosts/recording.lua](../runtime/lua/online/ghosts/recording.lua) refuses a recording that breaks them. The server uses the same lists as the online races, and [internal/ghosts/trials.json](../internal/ghosts/trials.json) has the games whose time trials have other laps.

## Look into a game

The command-line tool `restomod-cli` is on the [releases](https://github.com/moorhuhn-os/restomod/releases/latest) page. It unpacks the archive of a game:

```bash
restomod-cli unpack mhk_2 "Moorhuhn Kart 2/data/mhk2-00.dat" unpacked
```

Das verbotene Schloss, Tiger and Chicken and TINcan Escape have more than one archive. For them, give the tool the folder of the game instead.

It also has the commands `pack` for a new archive from a folder, `packmod` for a complete archive with mods, and `overlay` for a small archive that Moorhuhn Kart 2 and Thunder load on top of their own. When mods change the same thing, the last one counts.

## Games

The folder of a mod is in the folder with the ID of its game.

| Game | ID |
| --- | --- |
| Moorhuhn Kart | `mhk` |
| Moorhuhn Kart Extra | `mhk_1` |
| Moorhuhn Kart 2 | `mhk_2` |
| Moorhuhn Kart 3 | `mhk_3` |
| Moorhuhn Kart Thunder | `mhk_4` |
| TINcan Race | `tincan` |
| Moorhuhnjagd | `mh_1` |
| Moorhuhn 2 | `mh_2` |
| Moorhuhn Winter | `mh_winter` |
| Moorhuhn 3 | `mh_3` |
| Moorhuhn X | `mh_x` |
| Moorhuhn Wanted | `mh_wanted` |
| Moorhuhn Remake | `mh_remake` |
| Moorhuhn Invasion | `mh_invasion` |
| Moorhuhn Piraten | `mh_piraten` |
| Moorhuhn Director's Cut | `mhdc` |
| Moorhuhn: Schatz des Pharao | `mha` |
| Moorhuhn: Fluch des Goldes | `mha_2` |
| Schatzjäger | `schatzjaeger` |
| Schatzjäger 2 | `schatzjaeger_2` |
| Schatzjäger 3 | `schatzjaeger_3` |
| Moorhuhn Atlantis | `mh_atlantis` |
| Moorhuhn: Das verbotene Schloss | `mh_schloss` |
| Moorhuhn: Tiger and Chicken | `tiger_and_chicken` |
| TINcan Escape | `tincan_escape` |

TINcan Race has no mods yet. Dino and Aliens (`dino_aliens`) only works with `restomod-cli unpack` and `pack`.

# Restomod

A mod loader for older games. Choose a game, turn on some mods and press Play. Most of the games are about the Moorhuhn, and there are others such as TINcan Race and TINcan Escape.

- Downloads mods one by one, from the ones in this repository
- Sorts the mods of a game into categories and has a search for them
- Finds installed games by itself, on Windows and in CrossOver bottles and Wine prefixes on macOS and Linux
- Never changes the game folder, so there is nothing to back up or restore
- Combines several mods in the order you choose, and shows where they get in each other's way
- Has settings for many mods, such as sliders for the speed of a missile or the weight of the karts
- Runs scripts inside the game that can change how it works, not only how it looks
- Has a cheat menu for almost every game, in a console that opens with the key left of the 1
- Adds online races to Moorhuhn Kart Extra, 2, 3 and Thunder
- Adds online leaderboards to their time trials, where you can race against the ghosts of other players

## Install

Get the app for your system from the [releases](https://github.com/moorhuhn-os/restomod/releases) page. On Linux it needs GTK 4 and WebKitGTK 6.0. macOS blocks the first start, because the app is not notarized by Apple. Allow it in System Settings under Privacy & Security.

Games on macOS and Linux need [CrossOver](https://www.codeweavers.com/crossover) or Wine. Games in a CrossOver bottle start with CrossOver, and games in a Wine prefix with the `wine` in your `PATH`. To use another Wine, or for games in any other folder, choose the Wine program in the settings. On macOS that can also be an app that contains Wine.

## Find and remove games

At each start, and when you press the refresh button, the app looks for games in these folders and some levels below them:

| System | Folders |
| --- | --- |
| Windows | `C:\Program Files`, `C:\Program Files (x86)`, the games of Steam in both, `C:\Games`, `C:\GOG Games` |
| macOS and Linux | Drive C of all CrossOver bottles, of `~/.wine` and of the prefixes in `~/.local/share/wineprefixes` |

For a game in any other place, press "Add folder". You can choose the folder of a game, or a folder that contains several games. The app recognizes a game by the name of its program and the format of its archive, so the folder can have any name.

To remove a game from the app, right-click it. This also deletes its mods, including your own ones, and its settings. The game itself stays on your computer, and "Add folder" brings it back.

## Supported games

| Game | ID | Mods in this repository | Scripts |
| --- | --- | --- | --- |
| Moorhuhn Kart | `mhk` | yes | one version |
| Moorhuhn Kart Extra | `mhk_1` | yes | one version |
| Moorhuhn Kart 2 | `mhk_2` | yes | German V1.0 |
| Moorhuhn Kart 3 | `mhk_3` | yes | one version |
| Moorhuhn Kart Thunder | `mhk_4` | yes | one version |
| TINcan Race | `tincan` | | |
| Moorhuhnjagd | `mh_1` | yes | one version |
| Moorhuhn 2 | `mh_2` | yes | one version |
| Moorhuhn Winter | `mh_winter` | yes | one version |
| Moorhuhn 3 | `mh_3` | yes | one version |
| Moorhuhn X | `mh_x` | yes | one version |
| Moorhuhn Wanted | `mh_wanted` | yes | one version |
| Moorhuhn Remake | `mh_remake` | yes | one version |
| Moorhuhn Invasion | `mh_invasion` | yes | one version |
| Moorhuhn Piraten | `mh_piraten` | yes | one version |
| Moorhuhn Director's Cut | `mhdc` | yes | one version |
| Moorhuhn: Schatz des Pharao | `mha` | yes | one version |
| Moorhuhn: Fluch des Goldes | `mha_2` | yes | one version |
| Schatzjäger | `schatzjaeger` | yes | one version |
| Schatzjäger 2 | `schatzjaeger_2` | yes | one version |
| Schatzjäger 3 | `schatzjaeger_3` | yes | one version |
| Moorhuhn Atlantis | `mh_atlantis` | yes | one version |
| Moorhuhn: Das verbotene Schloss | `mh_schloss` | yes | one version |
| Moorhuhn: Tiger and Chicken | `tiger_and_chicken` | yes | one version |
| TINcan Escape | `tincan_escape` | yes | one version |

Scripts need the exact version of a game that [runtime/lua/games/index.lua](./runtime/lua/games/index.lua) lists. Mods that only change files work with every version. Moorhuhn Kart 2 is tested the most. If another game does not start or ignores its mods, please open an issue.

## Online races

The mod `multiplayer` for Moorhuhn Kart Extra, 2, 3 and Thunder adds a button "Multiplayer" to the main menu of the game. Choose a name and a driver, and then:

- **Quick play** joins the public lobby. When it is full, the server opens another one. It is only open without cheats and without mods whose changed values make the races unfair.
- **A private room** has a code of 5 characters for your friends. Its host chooses the laps and the class, and starts each race. The host also chooses if the players vote for the tracks or if they come at random. At random, each track comes once before one comes again.

A vote takes 10 seconds. If nobody votes or if there is a draw, chance decides.

The mod uses the public server `play-og.moorhuhn.online:24570`. The server only passes the karts on and trusts the players. The connection is not encrypted.

You can also run your own server. It needs Go to build and one port, 24570 by default, that is open for TCP and UDP:

```bash
go build ./cmd/multiplayer-server
./multiplayer-server -listen :24570
```

One server has the lobbies of all the games, and `-games mhk_2` limits it to some of them. `-help` shows the other options. Players set the address of the server in the console of the game with `server example.com:24570`.

## Time trials

The mod `time_trials` for the same games adds a leaderboard to the time trials. Each time trial that you finish goes there by itself, under the name that you choose. A switch next to the leaderboard turns that off, and then you submit your runs with a button. Choose a run on the leaderboard to race against its ghost. [time-trials-og.moorhuhn.online](https://time-trials-og.moorhuhn.online) shows all leaderboards in the browser.

A leaderboard shows the best run of each player, or all runs. There are no accounts, so anybody can use any name. That is why a code follows each name. The server makes it from the internet address of the player with a secret key, so it does not reveal the address. The same name with another code is probably another player. It can also be the same one after their address has changed.

The server believes the times. The mod does not submit a run if a cheat was on or if a mod with changed values makes the kart drive in another way.

With each run, the mod also sends which mods were on, their versions and their changed settings. The website shows them next to the run, and the games do not. It marks the mods that are not from this repository and the ones whose files are changed. All of this comes from the computer of the player, so it is a hint and no proof.

To run your own server, set its address in the console of the game with `ghost_server https://example.com`:

```bash
go build ./cmd/ghost-server
./ghost-server -listen :24580 -data ghosts
```

The folder `ghosts` then has all the runs. To remove a run, stop the server and delete its line in `runs.jsonl`. Behind a reverse proxy, name the header that has the address of the player, for example `-ip-header X-Real-IP`.

### Moderators

Moderators log in with the link at the end of each page. They can flag a run with a reason, which everybody can see. They can also hide it. A hidden run is not on the leaderboard and not in the games, and the website only shows it with the filter "Hidden runs".

The account `root` adds and removes moderators. Each one gets a random password and can change it. This command creates `root` or gives it a new password, also while the server runs:

```bash
./ghost-server -data ghosts -reset-root
```

## Make mods

[mods/README.md](./mods/README.md) explains how a mod is built. Your own mods go into the folder that the app opens with the folder button next to "Play".

To look into a game, unpack its archive with the command-line tool, which is also on the releases page:

```bash
restomod-cli unpack mhk_2 "Moorhuhn Kart 2/data/mhk2-00.dat" unpacked
```

Das verbotene Schloss, Tiger and Chicken and TINcan Escape have more than one archive. For them, give the tool the game folder instead of an archive.

It also has the commands `pack` for a new archive from a folder, `packmod` for a complete archive with mods, and `overlay` for a small archive that Moorhuhn Kart 2 and Thunder load on top of their own. When mods change the same thing, the last one counts. Dino and Aliens (`dino_aliens`) works with `unpack` and `pack` only.

## How it works

The app does not write a modified archive. It only works out what the new archive would look like and starts the game with a small DLL. When the game reads its archive, the DLL answers with the parts that mods changed and with the original file for the rest. The same DLL has [LuaJIT](https://luajit.org) for the scripts.

| Folder | Content |
| --- | --- |
| `app` | The app, made with [Wails](https://v3.wails.io) and Svelte |
| `cmd/restomod` | The command-line tool |
| `cmd/multiplayer-server` | The server for online races |
| `cmd/ghost-server` | The server for the leaderboards and ghosts |
| `internal` | Archives, mods, finding and starting games, lobbies, leaderboards |
| `runtime` | The DLL, its launcher and the script API |
| `mods` | The mods that the app offers |

## Build

You need Go, Node.js, the [Wails 3 CLI](https://v3.wails.io) and `i686-w64-mingw32-gcc`. The runtime comes first, because the app contains it. `runtime/build.sh` explains what it needs on macOS and Linux.

```bash
runtime/build.sh
cd app && wails3 task package
```

The app is then in `app/bin`. The tests run with `go test ./...`. With the path of a Wine prefix in `RESTOMOD_TEST_PREFIX` and a Wine program in `RESTOMOD_TEST_WINE`, they also try the runtime with a real Windows program.

## Wait, what?

Moorhuhn Kart games are the games of my childhood. I've always wanted to mod them, however it seems that there are a very few enthusiasts like me who are interested in modding these games.

Later, I've randomly stumbled upon the [QuickBMS](https://aluigi.altervista.org/quickbms.htm) scripts for unpacking and repacking data files. I've quickly put a script together, which was a simple but clunky Python CLI tool for unpacking and repacking data files (back then, it was just a wrapper for the QuickBMS binary). It also included a webserver for building, merging and downloading modded data files on the fly for casual people that are not familiar with programming or CLI tools.

Then, I discovered the [Moorhuhnverse Discord server](https://discord.gg/buJ64SrHxY) which is a community of fellow Moorhuhn enthusiasts. It turns out that there are some very talented people who modded a few Moorhuhn games alrady.

By exchanging knowledge and helpful tips, I've been able to understand how the data files are structured and how to modify them (before, I had no idea how to do that, and would only plug existing tools together). The Python scripts became a Go tool, and the webserver became the app you see here, which mods a game while it runs.

## Credits

This tool wouldn't be possible without the help of a few talented humans! I'd like to thank the following people for their incredible help towards making this tool a reality:

- **Luigi Auriemma**, for creating the original QuickBMS tool that sparked my interest in (mainly Moorhuhn Kart) modding and gave me hope that it's possible to do it;
- **pyramidensurfer**, for their incredible dedication towards understanding the Moorhuhn data file format, and for providing example code and tools to work with the data files;
- **Markimk13**, whose [mhk2-experiments](https://github.com/Markimk13/mhk2-experiments) are where the scripts for Moorhuhn Kart 2 have their addresses and the music crash fix from;
- **Blue Cap guy**, for their valuable insights and feedback on the tool;
- The entire **Moorhuhnverse Discord community** and other fellow Moorhuhn enthusiasts, for preserving the interest in Moorhuhn games;
- **...and you, for being invested in this project enough to read this far!**

Thank you all very much!

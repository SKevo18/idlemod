# Idlemod

A mod loader for the Moorhuhn games. Choose a game, turn on some mods and press Play.

- Downloads mods one by one, from the ones in this repository
- Finds installed games by itself, on Windows and in CrossOver bottles and Wine prefixes on macOS and Linux
- Never changes the game folder, so there is nothing to back up or restore
- Combines several mods in the order you choose, and shows where they get in each other's way
- Runs scripts inside the game that can change how it works, not only how it looks
- Has a cheat menu for almost every game, in a console that opens with the key left of the 1

## Install

Get the app for your system from the [releases](https://github.com/SKevo18/idlemod/releases) page. On Linux it needs GTK 4 and WebKitGTK 6.0. macOS blocks the first start, because the app is not notarized by Apple. Allow it in System Settings under Privacy & Security.

Games on macOS and Linux need [CrossOver](https://www.codeweavers.com/crossover) or Wine. Games in a CrossOver bottle start with CrossOver, and games in a Wine prefix with the `wine` in your `PATH`. To use another Wine, or for games in any other folder, choose the Wine program in the settings. On macOS that can also be an app that contains Wine.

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

## Make mods

[mods/README.md](./mods/README.md) explains how a mod is built. Your own mods go into the folder that the app opens with the folder button next to "Active mods".

To look into a game, unpack its archive with the command-line tool, which is also on the releases page:

```bash
idlemod-cli unpack mhk_2 "Moorhuhn Kart 2/data/mhk2-00.dat" unpacked
```

Das verbotene Schloss, Tiger and Chicken and TINcan Escape have more than one archive. For them, give the tool the game folder instead of an archive.

It also has the commands `pack` for a new archive from a folder, `packmod` for a complete archive with mods, and `overlay` for a small archive that Moorhuhn Kart 2 and Thunder load on top of their own. When mods change the same thing, the last one counts. Dino and Aliens (`dino_aliens`) works with `unpack` and `pack` only.

## How it works

The app does not write a modified archive. It only works out what the new archive would look like and starts the game with a small DLL. When the game reads its archive, the DLL answers with the parts that mods changed and with the original file for the rest. The same DLL has [LuaJIT](https://luajit.org) for the scripts.

| Folder | Content |
| --- | --- |
| `app` | The app, made with [Wails](https://v3.wails.io) and Svelte |
| `cmd/idlemod` | The command-line tool |
| `internal` | Archives, mods, finding and starting games |
| `runtime` | The DLL, its launcher and the script API |
| `mods` | The mods that the app offers |

## Build

You need Go, Node.js, the [Wails 3 CLI](https://v3.wails.io) and `i686-w64-mingw32-gcc`. The runtime comes first, because the app contains it. `runtime/build.sh` explains what it needs on macOS and Linux.

```bash
runtime/build.sh
cd app && wails3 task package
```

The app is then in `app/bin`. The tests run with `go test ./...`. With the path of a Wine prefix in `IDLEMOD_TEST_PREFIX` and a Wine program in `IDLEMOD_TEST_WINE`, they also try the runtime with a real Windows program.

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

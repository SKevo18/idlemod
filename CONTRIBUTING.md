# Work on Restomod

To make a mod, read the [modding guide](mods/README.md) instead. Mods need no build.

## How it works

The app does not write a modified archive. It only works out what the new archive would look like and starts the game with a small DLL. When the game reads its archive, the DLL answers with the parts that mods changed and with the original file for the rest. The same DLL has [LuaJIT](https://luajit.org) for the scripts.

| Folder | Content |
| --- | --- |
| `app` | The app, made with [Wails](https://v3.wails.io) and Svelte |
| `cmd/restomod` | The command-line tool |
| `cmd/multiplayer-server` | The [server for online races](cmd/multiplayer-server/README.md) |
| `cmd/ghost-server` | The [server for the leaderboards and ghosts](cmd/ghost-server/README.md) |
| `internal` | Archives, mods, finding and starting games, lobbies, leaderboards |
| `runtime` | The DLL, its launcher and the script API |
| `mods` | The mods that the app offers |

## Where the app looks for games

It looks in these folders and some levels below them, at each start and when you press the refresh button:

| System | Folders |
| --- | --- |
| Windows | `C:\Program Files`, `C:\Program Files (x86)`, the games of Steam in both, `C:\Games`, `C:\GOG Games` |
| macOS and Linux | Drive C of all CrossOver bottles, of `~/.wine` and of the prefixes in `~/.local/share/wineprefixes` |

It knows a game by the name of its program and the format of its archive, so the folder can have any name. Games in a CrossOver bottle start with CrossOver, and games in a Wine prefix with the `wine` in the `PATH`. Another Wine can be chosen in the settings, which only exist on macOS and Linux.

## Build

You need Go, Node.js, the [Wails 3 CLI](https://v3.wails.io) and `i686-w64-mingw32-gcc`. The runtime comes first, because the app contains it. `runtime/build.sh` explains what it needs on macOS and Linux.

```bash
runtime/build.sh
cd app && wails3 task package
```

The app is then in `app/bin`.

## Tests

```bash
go test ./...
```

With the path of a Wine prefix in `RESTOMOD_TEST_PREFIX` and a Wine program in `RESTOMOD_TEST_WINE`, the tests also try the runtime with a real Windows program.

## Release

Publish a release with a tag such as `v2.0.0`. The workflow adds the files. New and changed mods need no release, because the app takes them from the branch `master`.

<p align="center">
  <img src="app/build/appicon.png" width="128" alt="">
</p>

<h1 align="center">Restomod</h1>

<p align="center">
  A mod loader for the Moorhuhn games and other old games. Choose a game, turn on some mods and press Play.
</p>

## Installation

Download the app from the [latest release](https://github.com/moorhuhn-os/restomod/releases/latest).

| System | File | Good to know |
| --- | --- | --- |
| Windows | `restomod-windows-amd64.zip` | |
| macOS | `restomod-macos-arm64.zip` | Allow the first start in System Settings under Privacy & Security |
| Linux | `restomod-linux-amd64.tar.gz` | Needs GTK 4 and WebKitGTK 6.0 |

On macOS and Linux, the games also need [CrossOver](https://www.codeweavers.com/crossover) or Wine.

## Games

Restomod finds most installed games by itself. To add a game from another place, press "Add folder" and choose the folder of the game, or one that contains several games.

To remove a game, right-click it. This also deletes its mods and their settings, but the game stays on your computer.

Restomod never changes the files of a game. It supports all Moorhuhn Kart games, most of the other Moorhuhn games, and TINcan Race and Escape. Here is the [full list](mods/README.md#games).

## Mods

1. Press the arrow next to a mod to download it.
2. Turn it on or off with its switch.
3. Press Play.

Each mod also has a button for its readme, and many have one for settings. The arrow comes back when there is an update. To delete a mod, turn it off and press the bin. If 2 mods change the same thing, the lower one in the list wins, and you can drag them into another order.

If you have another version of a game than the one a mod is made for, Restomod warns you. You can still try the mod.

To make your own mods, read the [modding guide](mods/README.md).

## Online races

The mod Multiplayer adds races over the internet to Moorhuhn Kart Extra, 2, 3 and Thunder.

## Time trials

The mod Time Trials adds online leaderboards and ghosts to the same games. [time-trials-og.moorhuhn.online](https://time-trials-og.moorhuhn.online) shows all leaderboards.

## Credits

- Luigi Auriemma for [QuickBMS](https://aluigi.altervista.org/quickbms.htm), which started it all
- pyramidensurfer for reverse-engineering the data files of the games
- Markimk13 for [mhk2-experiments](https://github.com/Markimk13/mhk2-experiments), with many addresses of Moorhuhn Kart 2 and the fix for its music
- MoorBOOST (Max) for the Moorhuhn Universal Viewer
- Blue Cap guy and the [Moorhuhnverse Discord community](https://discord.gg/buJ64SrHxY) for ideas and feedback
- SKevo, author and lead developer

## License

MIT. [CONTRIBUTING.md](CONTRIBUTING.md) explains how Restomod works and how to build it.

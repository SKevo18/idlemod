---
name: test-mod
description: Checks a Restomod mod without the game and in the running game, and finds out why it does not work. Use after a change to a mod, before a pull request, or when a mod has no effect, shows a warning or crashes the game.
---

# Test a mod

Begin without the game, because that takes seconds. All paths here start at the root of the repository.

## Without the game

Check the READMEs, settings and patches of all mods:

```bash
go test -run Repository ./internal/mod ./internal/library
```

See what a mod changes, with the original archive of the game. Git ignores the folder `unpacked`.

```bash
go run ./cmd/restomod packmod mhk_2 "path/to/original.dat" unpacked/modded.dat mods/mhk_2/kart_physics
go run ./cmd/restomod unpack mhk_2 "path/to/original.dat" unpacked/original
go run ./cmd/restomod unpack mhk_2 unpacked/modded.dat unpacked/modded
git diff --no-index unpacked/original unpacked/modded
```

With `--settings`, `packmod` takes a JSON file such as `{"values": {"kart_physics": {"grip": 0.5}}}`. Without it, a mod with settings has to say `0 changed files`.

Try a script with the exe of the game, but without starting it. This finds wrong addresses and bytes, and it uses each entry of the console once. It cannot tell if a cheat does what it says.

```bash
runtime/build.sh
wine build/deps/check.exe "path/to/game.exe" mods/mhk_2/cheat_menu
```

The build is only needed once, and again after a change in `runtime/`. Its head explains what it needs.

## In the game

In the app, the button "Open mods folder" opens the folder for own mods of a game. Copy the folder of the mod into it and press the refresh button. An own mod takes the place of an official one with the same ID, so delete the copy after the test, or it hides all updates.

On macOS and Linux, `runtime/test/harness.py` starts a game with mods that nobody sees or hears. It can also run Lua inside the game and take pictures. It uses the same build, and its head explains the rest.

```bash
python3 runtime/test/harness.py start test "path/to/game.exe" mods/mhk_2/cheat_menu
python3 runtime/test/harness.py lua test 'restomod.menu.run("speed 2") return restomod.menu.find("speed").value'
python3 runtime/test/harness.py shot test build/picture.png
python3 runtime/test/harness.py log test
python3 runtime/test/harness.py stop test
```

- Measure something that shows the effect, and compare it with a game without the mod. Many bugs only show after a while or with other karts close by.
- Try the mod together with the others of the game, and also in the menu, after "repeat the race" and in the next race.
- The mods `time_trials` and `multiplayer` use public servers, and a time trial is sent by itself. Leave them out, unless the test is about them. Then set `RESTOMOD_GHOST_SERVER` or `RESTOMOD_SERVER` to a [server of your own](../../../CONTRIBUTING.md#how-it-works).

## Read the log

The app shows errors after the game ends. The whole log is `restomod/plans/<folder of the game>/restomod.log` in the settings folder of the user, which is `%AppData%` on Windows, `~/Library/Application Support` on macOS and `~/.config` on Linux.

| Text | Meaning |
| --- | --- |
| `mod loaded` | The script ran without an error. It can still fail later. |
| `expected ..., found ...` | The address is wrong, or the game is another version. If the found bytes start with `E9`, another script has already hooked the function. Use `restomod.hook` then, because several mods can share it. |
| `the game has no memory there` | The address is not in this exe at all |
| `error in the hook`, `error in a handler` | The script failed there, and this part of it is off until the next start |
| `lines ... are not in ...` | The file has fewer lines than the patch needs, so this is another version of the game |
| `not in the archive` | The path is wrong. `unpack` writes the right one. |
| `access violation at ...` | The game crashed. Look up the addresses in this line with the skill `inspect-game`. |

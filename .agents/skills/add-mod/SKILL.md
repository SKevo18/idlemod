---
name: add-mod
description: Makes a new mod for Restomod or changes an existing one, from the right kind of file to the pull request. Use when the user wants a mod for one of the supported games, settings for a mod, or help with publishing it.
---

# Add a mod

Read the [modding guide](../../../mods/README.md) first. It describes every file of a mod, the settings and the IDs of the games. This skill adds the order of the work and the mistakes that are easy to make. All paths here start at the root of the repository.

## Find the place

1. A mod is the folder `mods/<game>/<mod>`. Look at the other mods of the game, because one of them may already do it or only need another setting.
2. Find out where the game has the value or the rule. The skill `inspect-game` helps with that.

## Take the smallest way

| What changes | What to use |
| --- | --- |
| A value or a text in a text file | `mod.gopatch` |
| A picture, a sound, a model or a level | The changed file in `source/`, in the format of the original |
| Something that is in no file | `init.lua`, see the skill `write-script` |
| Something that players can choose | `config.json`, together with one of the others |

Do not put a whole text file into `source/`, because then other mods cannot change the rest of it.

## Write mod.gopatch

| Header | What it does |
| --- | --- |
| `@ + file.txt 12 0 true` | Replaces line 12 with the first line below the header, line 13 with the second one, and so on |
| `@ + file.txt 12 0 false` | Puts the lines below the header in front of line 12 |
| `@ - file.txt 12 14 true` | Removes the lines 12 to 14 |
| `@ - file.txt 12 14 false` | Empties the lines 12 to 14 |

- The numbers count the lines of the original file, whatever other patches do to it.
- Write nothing below a header with `-`. Lines there are ignored, but Restomod 2.0.0 still writes them into the file.
- Empty lines and lines that start with `#` are ignored, and a line that starts with `@` is a new header. There is no escape for that, so put a space in front. A line with only a space stands for an empty one.
- Many text files of the games are in Windows-1252 and not in UTF-8. Write a letter such as `ä` as the single byte of that encoding, or the game shows wrong letters.
- Another version of the same game, such as the English one, can have other line numbers.

## Add settings

- The defaults are the values of the game. To check that, run `packmod` from the skill `test-mod` without any settings. It has to say `0 changed files`.
- Set `unfair` if changed values can make the player's kart better than the others.

## Describe it

```markdown
# Heavy Karts

> All karts are heavier, so they push each other away.

**Made by:** Name of the author

**Category:** Gameplay

What players have to know, such as how to use the mod and what does not work with it.
```

The app shows this text to players, so leave out how the mod works inside.

## Publish it

1. Test the mod with the skill `test-mod`.
2. Open a pull request. Once it is in the branch `master`, the app offers the mod to everybody without a new release.

Players have the files of `runtime/` from the last release of the app. A mod that needs a change there only works after the next release, so put what it needs into its own folder `lua`.

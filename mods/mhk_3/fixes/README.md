# Fixes

> Fixes races that do not start when you press Space, and keeps the blue dot of a rocket on the minimap for as long as it flies.

**Category:** Fixes

## Start of a race

The game makes the clock of a race without setting it to zero. If the memory held an old number, the race takes it over while it waits for the key. The key starts the clock from zero, but the karts only move once it has passed the old number, which can take forever. This mod sets the clock to zero.

It also fixes 2 related problems. A pause before the start delayed the karts too, and the game skipped the keyboard whenever the mouse sent too much at once. In addition, the race starts with Enter, and with a key that is already down.

## Rocket on the minimap

In the original game, the dot disappears when something happens to the driver who fired the rocket, or when he finishes. With the mod Multiple Items there can be more rockets, and up to 12 of them get a dot.

# Crash Fixes

> Fixes a crash that can happen when a race starts, and another one with too many slime balls.

**Category:** Fixes

**Music:** The game refills its music from a second thread every 100 ms. When a race starts, it frees the music without waiting for a refill that is still running. This mod stops the timer first and then waits. [mhk2-experiments](https://github.com/Markimk13/mhk2-experiments) found the cause and fixes it the same way in the exe.

**Slime balls:** The physics of the game has room for 104 things, and only 50 of them can move at once. A slime ball after that is not pushed and drops in front of the kart, and with no room left the game crashes. This mod makes room for 131 things, of which 127 can move. If even that is almost full, the oldest slime ball bursts to make room for a new one.

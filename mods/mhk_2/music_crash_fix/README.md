# Music Crash Fix for Moorhuhn Kart 2

> Fixes a crash of the original game that can happen when a race starts.

**Category:** Fixes

The game refills its music from a second thread every 100 ms. When a race starts, it frees the music without waiting for a refill that is still running. This mod stops the timer first and then waits.

[mhk2-experiments](https://github.com/Markimk13/mhk2-experiments) found the cause and fixes it the same way in the exe.

This is a script, so it only works from the Restomod app.

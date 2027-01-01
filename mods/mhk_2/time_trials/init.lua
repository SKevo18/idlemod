-- Time trials against the ghosts of other players in Moorhuhn Kart 2. This file tells the shared code in
-- runtime/lua/online/ghosts how to start a time trial, and how the drives of this game are saved.
local ghosts = require "online.ghosts"
local recording = require "online.ghosts.recording"
local menu = require "mod.menu"
local trial = require "mod.trial"
require "mod.finish"
local mhk2 = restomod.game

ghosts.run {
    id = "mhk_2",
    drivers = mhk2.drivers,
    tracks = mhk2.tracks,
    classes = {"50 cc", "100 cc", "150 cc"},
    laps = {mhk2.laps},
    default_class = 3, default_laps = mhk2.laps,
    language = "de",
    format = recording.format(1, {
        {"x", "i32", 1000, -2000, 2000}, {"y", "i32", 1000, -2000, 2000}, {"z", "i32", 1000, -2000, 2000},
        {"a", "i16"}, {"b", "i16"}, {"c", "i16"},
    }),
    menu = menu.show,
    phase = trial.phase,
    start = trial.start,
}

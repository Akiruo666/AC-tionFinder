# AC-tionFinder

In-game app for Assetto Corsa (Custom Shaders Patch, Lua) for watching replays:

- a **live classification** of every car with the time gap (and metres/feet) to the car ahead and to the leader, coloured yellow / orange / red when cars are close;
- after the replay has been analysed, the **overtakes** and **battles** of the replay, with a click to jump to that moment and follow the right car, and *Best moment* / *Next red* buttons for screenshots.

It is the in-game successor of the Windows program [AC Overtake Finder](https://github.com/Akiruo666/OvertakeFinder), without the replay cutting, track map and charts.

Status: **in development** (version 0.43, see `apps/lua/ACtionFinder/manifest.ini`). The design and the algorithms are described in [docs/SPEC.md](docs/SPEC.md); every setting of the three windows is explained in [docs/SETTINGS.md](docs/SETTINGS.md).

## Install

Copy the folder `apps/lua/ACtionFinder` of this repository to `assettocorsa/apps/lua/ACtionFinder`
(the `apps` folder of this repository goes into the Assetto Corsa root folder). Start a replay and
open *AC-tionFinder* from the app bar on the right.

## What the proof of concept does

- **Classification**, in replays and live (the status line says which: replay, or the live
  session type). Two views:
  - *On track* (default): every car at the current moment, ordered by lap + spline position, with
    the estimated gap to the car ahead (time and metres/feet) and to the leader, rows coloured by
    the gap to the car ahead;
  - *Lap times*: ordered by best lap, like the practice and qualifying classification.

  Click a row (for example the name) to follow that car. The lap count is reset on a new
  session, a car teleport (back to the pits) and a driver connecting or disconnecting.
- **Tower** (separate window *AC-tionFinder Tower* in the app bar): a minimal classification like
  on TV: lap and race time on top, then position, the skin's livery icon, the name and the gap to
  the car ahead, coloured when cars are close; the leader in blue. Right click on the tower:
  full names or initials, and extra columns (gap to the leader, distance, lap, last and best lap,
  speed, car number) and the tyre compound (icon, letter or off). Click a row to follow that car. It hides itself while CSP makes a
  screenshot (photo mode). A car that teleports back to the pits keeps its place (shown as PIT)
  instead of jumping to the top.
- **Relative** (separate window *AC-tionFinder Relative*): the cars around the followed car as
  they drive on the track now (up to half a lap ahead above, up to half a lap behind below), with
  the time and distance to each. Name colours: white on the same lap, blue for a car laps behind,
  green for a car laps ahead; the followed car turns blue when a car shown behind it is a lap
  ahead. Gear icon (mouse over the window) or right click: 1–5 cars ahead and behind, race
  position, livery icon, full names or initials (max. 3 characters), time and/or distance.
- **Jump test**: jumps in the replay with `ac.setReplayPosition` (buttons, slider) and keeps
  following the same car, or jumps back 10 s and follows another car. It shows whether the jump worked.
- **Replay file**: finds the replay that plays (`ac.getReplayFilename()`, else `cfg/race.ini`),
  reads it (speed test) and lists its cars, with a check that car N in the file is car N in the game.
- **CSP check**: which CSP functions and fields this CSP version has. Send a screenshot of this
  tab when something does not work.

## Code layout

`apps/lua/ACtionFinder/ACtionFinder.lua` only loads the modules below, in this order; they share
one environment, so the three windows use one calculation of the race and one set of settings.

| File | Contents |
|---|---|
| `src/app/core.lua` | shared libraries and helpers |
| `src/app/settings.lua` | settings and keeping them ([docs/SETTINGS.md](docs/SETTINGS.md)) |
| `src/app/common.lua` | colours of close cars, replay state, following a car |
| `src/app/race.lua` | classification, lap counting, timing gaps, trends, pit stops |
| `src/app/replay.lua` | jumping in the replay, the replay file, laps and lap times from it |
| `src/app/cars.lua` | names, initials, livery per car; hiding for screenshots |
| `src/app/sectors.lua` | current lap and sector times, F1 colours |
| `src/app/update.lua` | what runs every frame |
| `src/ui/draw.lua` | tyres, trend arrows, sector label, shared menu items |
| `src/ui/window.lua` | background, text size, auto size |
| `src/actions.lua` | overtakes, battles and stunts (pure Lua, the rules of AC Overtake Finder) |
| `src/app/actionsjob.lua`, `src/windows/actions.lua` | running it on the replay, and the tab *Actions* |
| `src/ui/controls.lua` | building blocks of the settings windows: tabs, choices on one line, check boxes and counters with tooltips |
| `src/windows/main.lua`, `tower.lua`, `relative.lua` | the three windows |
| `src/replayfile.lua`, `names.lua`, `timing.lua`, `sectorcalc.lua` | replay reader, initials, timing gaps, sector times (plain LuaJIT, tested on their own) |

## Tests outside the game

```bash
luajit tests/test_replayfile.lua <file.acreplay>
python3 tests/compare_python.py <OvertakeFinder checkout> <file.acreplay>
luajit tests/smoke_app.lua <file.acreplay>
luajit tests/live_sessions.lua
luajit tests/test_names.lua
luajit tests/test_unwrap.lua
luajit tests/test_timing.lua
luajit tests/test_laptimes.lua
luajit tests/test_api_check.lua
luajit tests/test_sectors.lua
python3 tests/make_v2_fixture.py <OvertakeFinder checkout> <v2 replay> <fixture folder>
luajit tests/test_v2_replay.lua <fixture folder> <v2 replay>
luajit tests/race_start.lua
luajit tests/test_order.lua
luajit tests/test_names_cars.lua
luajit tests/test_positions.lua
luajit tests/test_settings_ui.lua
python3 tests/make_actions_fixture.py <OvertakeFinder checkout> <replay> <fixture folder>
luajit tests/test_actions.lua <fixture folder> <replay> [v2 fixture folder]
luajit tests/test_start_spread.lua <v16 race replay> <v2 fixture folder>
```

The first two print the same car list (Lua reader against the Python reader of AC Overtake
Finder). The smoke test runs the app with fake game functions to catch Lua errors; it does not
show what the game really does. `live_sessions.lua` plays qualifying followed by a race with fake
cars (lap counts reset to 0, grid, a late lap count, a teleport) and checks order and laps.

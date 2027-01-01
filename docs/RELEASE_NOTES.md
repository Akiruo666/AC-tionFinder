# AC-tionFinder – release notes

## 0.43

- **Overtakes, battles and stunts** in replays: a new tab *Actions* in the main window lists every
  overtake (marked: lapping, off track, contact, start), every battle (the start, duels and trains
  of three or more cars) and every stunt (jumps, two wheels, on its side or roof), with a score,
  filters and sorting. A click jumps to 3 s before the moment and follows the car. The rules are
  those of AC Overtake Finder, and the results are the same on the test replays. Found
  automatically in about a second after the laps are read. Jumps and two wheels need the wheel
  load, which new-format replays do not have.

---

# AC-tionFinder 0.42 – release notes

AC-tionFinder is an in-game Lua app for Assetto Corsa with Custom Shaders Patch (CSP). It shows a
live classification with real time gaps, a TV-style tower and a relative window, live and in
replays. This is the first summary of everything built so far (versions 0.1 to 0.42).

**Install:** copy the folder `apps/lua/ACtionFinder` to `assettocorsa/apps/lua/ACtionFinder`, start
a session or a replay and open the windows from the app bar on the right.

**Needs:** CSP with Lua apps. Replays in the new format of CSP 0.3.2 need CSP 0.3.2 or newer
(`ac.ReplayFile`). Every CSP call is guarded: when a feature is missing in a CSP version, the app
says which one (tab *CSP check* in the main window).

---

## Highlights

- **Real time gaps** ("how long ago was the car ahead here", like race timing loops, but
  everywhere on the track), live and in replays, exact also right after a jump in a replay.
- **Both replay formats**: the classic format (version 16, read by the app itself) and the new
  compressed format of CSP 0.3.2 (read through CSP's `ac.ReplayFile`).
- **Three windows**: a main window with the full classification, a TV-style **tower** with two
  styles (*Tower*: all cars, *Positions*: the cars around you) and a **relative** window with the
  cars around you on the track.
- **Practice and qualifying by best lap, races by position**, automatically, live and in replays
  (also for renamed replay files).
- **Current lap and sector times** with F1 colours (purple / green / yellow), pit stops and tyre
  laps, fuel and laps of fuel left, gear, car and brand, first names.
- **Settings in tabs** with a short explanation on every setting.

---

## General

### Classification and timing
- Order on the track from laps and the position along the AI line; a grid rule handles cars that
  start behind the finish line, also AI cars in offline races.
- **Time gaps**: *Timing* (default; from the replay file in replays, from the last minutes of
  driving live) or *Estimate* (distance / speed).
- **Order**: *Automatic* (best lap in practice, qualifying, hotlap and time attack; on track in a
  race), *On track* or *Best lap*. The session type comes from the game live, and in replays from
  the letter in the file name (R, Q, P) or, for a renamed file, from the start of the field.
- **Trend arrows** at every sector line (the gap got smaller or bigger, green = good for that
  driver), and an optional **sector label** with the change or the gap at the line.
- **Lap times** of online cars in replays are calculated from the line crossings in the replay
  file. A lap or sector in which a car teleported (e.g. to the pits) or had no data does not count.

### Current lap and sectors
- The time in the current lap and one column per sector of the track, with F1 colours decided
  when the sector is done. Sector lines of the track are used as they are (lines a few metres
  apart are merged); the lap runs from the real finish line.

### Pit stops, tyres, fuel
- **Pit stops** (standing still in the pit lane, not before the race start) and **laps on these
  tyres** (line crossings since the last stop). In new-format replays also returns to the pits
  (teleports), correct right after a jump.
- **Fuel** in litres and **laps of fuel left**, measured from the fuel used over the distance
  driven (a first estimate after a fifth of a lap), coloured from 5 laps left down.
- Tyre compound as an icon or a letter.

### Replays
- The replay that plays is found automatically; the laps, timing and sectors are worked out in
  slices with a visible percentage, so the game keeps running smoothly.
- New-format replays (CSP 0.3.2): positions, connected state and teleports from CSP; disconnected
  drivers are shown as `OUT` at the bottom.
- Jumping in the replay keeps the order, laps, lap times and sectors right.

---

## Main window

- Tab **Classification**: every car with lap, gap to the car ahead (time and distance), gap to the
  leader, speed, and optional columns: tyres, car (full / short / brand), gear, pit stops and tyre
  laps, fuel, current lap and sectors. By best lap it shows the difference in best lap to the car
  ahead and to P1. Click a row to follow that car.
- Tab **Settings** (new in 0.42): the settings shared by all windows – order, time gaps, metres or
  feet, sector colours and how long the previous lap stays.
- Tabs **Jump test**, **Replay file** (the replay with its cars and lap times, stored and
  calculated) and **CSP check** (what this CSP version offers, the track's sector lines).

## Tower

- TV-style header with the lap (`LAP 7/15`), `LIVE` or `REPLAY`, the race time or the time left,
  and a **button to switch style** in one click.
- Two **styles**, each with its own columns:
  - **Tower**: all cars.
  - **Positions**: the cars around the followed car (or your own car), 3 ahead and 3 behind by
    default, with the leader on top as an option.
- **Interval**: the gap to the car above, or to the followed car (`+` ahead of it, `-` behind it).
- **Columns of your choice, in your order** (Up / Down): car, tyre, interval, gear, gap to the
  leader, distance, lap, last and best lap, speed, pit stops, tyre laps, fuel, laps left, current
  lap, sector times, car number.
- Names in full, first names or initials; livery icons; gap colours; trend arrows and sector
  label; font size, auto size and background. Hides itself on screenshots.

## Relative

- The cars around you **as they drive on the track**, with time and distance, to you or to the
  next car.
- Lap difference colours (blue: a lap down, green: a lap up) and a **flashing blue bar** when
  lapping is closer than 1 s (setting).
- Close-car colours, race position (the same as in the tower), names, car, livery, tyres, pit
  stops, fuel, trend arrows and sector label.
- **Fading title bar** when the window is not used (CSP's fading windows), a **row background**
  for readability and an optional **title line** with the column names.
- Option to hide cars in the pits and to switch off clicking (so no car gets followed by accident).

---

## Confirmed in the game

The user tested in the game: live races offline against AI and online, practice and qualifying
(automatic order by best lap), classic and new-format replays (reading through `ac.ReplayFile`,
teleports, disconnected drivers), the race start fixes, fuel of AI cars, first names and the car
column, the brand, the gear, the tower styles and the switch button, the Up / Down buttons, the
relative positions and the row background.

## Not confirmed in the game yet

- The flashing blue bar and the fading title bar of the relative window.
- The settings in tabs and the relative title line (0.42).
- The fuel of the player's own car on a short track (on the Nordschleife the estimate takes long).
- Whether the game gives the gear of other cars online and in replays.
- Gaps from the replay file after a teleport in a real practice replay (tested with the user's
  data, not in the game).

## Known limitations

- **Fuel of other players** online and in replays: the game does not send it (shown as `-`).
- **Tyre changes** at a pit stop are not known: every stop counts as new tyres.
- **New-format replays**: the field names of CSP's replay events are not documented; the app
  guesses them and shows what it found in the tab *Replay file*.
- **Lap 1 offline**: the game keeps the distance driven only for the player's car; the app no
  longer relies on it for AI cars.
- The tower's columns can be ordered; the main window and the relative window have fixed column
  orders.

---

## Not added yet (planned in `docs/SPEC.md`)

- ~~Overtakes list and battles list~~ (added in 0.43, with the stunts).
- **Best moment / previous / next** buttons for screenshots, settings of the battle detection, and
  markers per driver on a timeline.
- **Contacts** from new-format replays (recorded by CSP, not used yet).
- **Damage** column (stored in new-format replays when the server has damage on).
- A fresh start of the classification when one practice session follows another.
- Checking the finish line on tracks where the AI line starts oddly (only the sector lines are
  shown in *CSP check*).
- **Drag and drop** for the column order (Up / Down buttons for now), and a column order for the
  main window and the relative window.

# AC-tionFinder – handover specification

An in-game app for Assetto Corsa (Custom Shaders Patch Lua app) that, while a
replay plays, shows a live classification with time gaps and finds the
overtakes and battles of the replay so you can jump to them.

It is the in-game successor of the Windows program **AC Overtake Finder**
(repository `Akiruo666/OvertakeFinder`, Python/Tkinter). Everything below was
worked out and tested there; this document is what a new session needs to
rebuild it in Lua without reading that whole conversation. The Python files
named here are the reference implementation: read them when a detail is
unclear.

---

## 1. Goal and scope

**In the app**
1. **Live classification** of every car at the current replay moment (all cars,
   not only the followed one).
2. **Overtakes list** and **battles list** after the replay has been analysed,
   with a click that jumps to that moment and focuses the right car.
3. **Best moment / previous red / next red** buttons for screenshots.
4. Settings for the battle detection (same defaults as below).

**Not in the app** (stays in the Windows program, or is dropped)
- Cutting/saving a new replay, the camera plan file.
- Track map and charts.
- Reading the track's 3D model (`.kn5`) for off-track / pit lane checks: too
  heavy in Lua; the tyre-dirt fallback is used instead (see 6.4).

**User preferences learned so far**
- The user (Dutch speaking) uses it for replays and screenshots: close cars,
  side by side moments and overtakes make the best material.
- Gaps are shown in **time**, with metres or feet next to it (unit switch).
- Colours: yellow / orange / red for close gaps, rows coloured by the gap to
  the car ahead.
- Long details belong in collapsed sections (closed at start).

---

## 2. Recommended order of work

1. **Proof of concept**
   - find and read the replay that is playing (section 3);
   - live classification from the game's own car data (section 5.1), no analysis yet;
   - test whether CSP can **jump in a replay** (set the replay frame/time) and
     **focus a car** (`ac.focusCar`, already used by the old app). Find the
     exact API in the CSP Lua SDK (`lua/ac_common.lua` / `ac_*.lua` definitions
     shipped with CSP, or the CSP wiki) and note the minimum CSP version.
2. **Replay reader in Lua** (section 4), spread over frames, with progress.
3. **Gap measurement** (section 6) → exact live gaps for the classification.
4. **Overtakes** (section 7) and **battles** (section 8) with their lists.
5. Settings, sorting, filters, polish.

Measure the reading speed early: online race replays are 50–100 MB, 30 cars,
~55,000 frames (27 minutes).

---

## 3. Finding the replay that plays

Taken from the existing app `lua_app/OvertakeFocus/OvertakeFocus.lua` in the
OvertakeFinder repository (works today):

- Replay folder: `ac.getFolder(ac.FolderID.Replays)`.
- The replay that is playing: `cfg/race.ini` (`ac.getFolder(ac.FolderID.Cfg) .. '/race.ini'`),
  section `[REPLAY]`, key `FILENAME`, only when `ACTIVE` is not `0`. FILENAME can
  be a bare name, a path relative to the replay folder (e.g. `temp\name.acreplay`)
  or a full path.
- Replay active: `ac.getSim().isReplayActive`.
- Replay time: `sim.replayCurrentFrame * sim.replayFrameMs / 1000`, or
  `sim.replayCurrentTime` on other CSP versions (read the fields with a pcall,
  they differ between versions).
- Files are read with `io.load(path)` (whole file as a Lua string).

The game does not tell the app the replay's file name in any other way, so
race.ini is the source. Content Manager may rename files; fall back to letting
the user pick a file (`os.openFileDialog` was used in the old app).

---

## 4. The .acreplay format (version 16)

Reference: `acreplay.py`. Community source: abchouhan/acreplay-parser. Little
endian; a *string* is `uint32 length` + UTF-8 bytes.

```
uint32  version                         (16 in all files seen)
float64 recording interval in ms        (30.0 so far → 33.3 frames/s)
str     weather, track, track layout
uint32  num_cars, recording_index, num_frames, num_track_objects
byte[(4 + 12 * num_track_objects) * num_frames]      sun / track object data (skip)
per car:
  str    car model, driver, nation, team, skin
  uint32 frame_count, num_wings
  byte[20]
  frame_count frames; frame stride = 256 + 20 + 4 * num_wings bytes
         (the very last frame has no 20-byte gap)
  uint32 lap_count, then lap_count × (uint32 lap_time_ms, uint32 flag)
trailer (CSP data, ignore)
```

The frame size depends on `num_wings` per car and the header on
`num_track_objects`, so nothing is a fixed size: walk the file.

**Offsets inside the 256-byte car frame**

| Offset | Type | Meaning |
|---|---|---|
| 0 | 3 × float32 | position x, y (up), z in metres |
| 164 | 3 × float16 | velocity m/s (speed = 3.6·√(x²+y²+z²) km/h; ignore NaN / > 1500) |
| 170 | float16 | rpm |
| 212 | float16 | steer (deg) |
| 220 | uint32 | time in the current lap (ms) |
| 224 | uint32 | last lap (ms) |
| 228 | uint32 | best lap (ms) |
| 234 | uint8 | gear (0 = R, 1 = N, 2 = 1st) |
| 235 | 4 × uint8 | tyre dirt per wheel (> 0 on all four = all wheels off the tarmac) |
| 244 | uint8 | gas |
| 245 | uint8 | brake |
| 246 | uint8 | lap number, 0 = first lap |

In Lua (LuaJIT): read the file once with `io.load`, then use `ffi.cast` on the
string's bytes (`ffi.cast('const uint8_t*', s)`) and read floats/ints through
`ffi.cast('const float*', ptr + offset)` etc. Float16 needs a small decoder.
Only keep what is needed per car: positions (x, y, z), speed, lap index, lap
timer, brake, min tyre dirt. Store in flat FFI arrays (`ffi.new('float[?]', n)`),
not Lua tables of tables, to keep memory and GC low.

**Pitfalls seen in real files**
- **Cars without data.** Online replays list cars whose every position is
  (0,0,0); treat them as "no position data" and leave them out.
- **Unusable lap fields.** Network cars have a lap field that stays 0 and an
  empty lap timer, so their lap is unknown (show `-`). If the lap number never
  changes but the lap timer restarts (jumps back > 1 s), count laps from the
  timer (`_usable_laps`).
- **Per-car frame count.** `frame_count` differs per car; the replay length is
  the smallest one.
- **Teleports.** Jumps > 15 m between two frames (pit reset, glitch) are not
  counted as driving distance.

---

## 5. Live classification

### 5.1 Before the analysis is done (estimate)
Order cars by distance along the lap. CSP gives per car a spline position
(normalised 0–1 progress along the AI line, `car.splinePosition`) and lap
count. Progress = laps + spline; the gap in metres ≈ Δprogress × track length,
and the time gap ≈ metres / speed of the car behind (rough in corners; mark it
as an estimate).

### 5.2 After the analysis (exact)
Use the measured time gaps (section 6) at the current replay frame.

### 5.3 Columns
Position, driver, lap, **gap to the car ahead** (time, coloured), gap to the
car ahead in m/ft, **gap to the leader** in time, speed.

- **Time gap to the leader** = how long ago the leader was at this car's spot;
  the same method as 6.1, but searching the leader's history (the pair search
  only covers cars within a few hundred metres, so do this one separately).
- **Lapped car**: show `+1 lap` (`+N laps`).
- A click on a row focuses that car.

### 5.4 Colours
Shared by the classification rows and the lists:

| Gap | Level | Strong colour | Light (row background) |
|---|---|---|---|
| side by side, or < 0.2 s | red | `#e53935` | `#ffcdd2` |
| < 0.5 s | orange | `#fb8c00` | `#ffe0b2` |
| ≤ close_s (1.0 s) | yellow | `#fdd835` | `#fff9c4` |
| ≤ battle_s (2.0 s) | grey (still in battle) | `#9e9e9e` | `#eeeeee` |
| above | none | | |

Yellow goes up to the *close* setting, so colours and battle detection agree.

---

## 6. Measuring the gap between two cars

Reference: `battles.py` (`_pair_series`, `_match`, `_refine`, `_lead_changes`).
This is the core; it is accurate with and without a racing line.

### 6.1 Time gap
The gap is measured the way race timing does it: **how long ago the car in
front was at the spot where the car behind is now**.

For a pair (a, b) at frame f:
1. Search car a's own recorded path for the point nearest to b's position at f
   (3D distance) → frame t (with sub-frame precision: project b onto the
   segments t-1..t and t..t+1).
2. `gap = (f - t) * interval`. Positive: a is ahead. Negative: b is ahead
   (a gets there later). This works without knowing who is in front.
3. `along` = distance driven by a between t and f (metres along the road, from
   a's cumulative driven distance) → the gap in metres.
4. `lateral` = distance from b to a's path; if it is > 12 m the match is not
   valid (other route, pit lane next to the track) → gap unknown.
5. **Side by side** = |along| < 4 m (the car centres overlap).

**Making it fast**
- Sample every 3rd frame (90 ms).
- **Rough distance first.** Skip pairs further apart than 250 m along the lap
  (450 m without a racing line, because the estimate drifts). Use the skip to
  jump ahead: two cars close in at most ~60 m/s, so skip
  `(|e| - 250) / (60 · 0.09)` samples.
- **First search.** Guess t from progress (binary search on a running maximum
  of a's progress for b's progress), then search ±50 frames (±130 without a
  racing line).
- **Following searches.** Once matched, the next search starts at
  `t + 3` ± 8 frames; if the minimum lies on the edge, widen to ±32 once.
- A match on frame 0 or the last frame is invalid (a was never / not yet there).
- No gap when either car is slower than 15 km/h (stopped, pit stop) or in the
  pit lane.

Store per pair and sample: gap (or nil), side (bool), lap difference q, along.
For 30 cars that is 435 pairs × ~18,000 samples: use FFI arrays, and run the
work in slices per frame (coroutine) with a progress percentage.

### 6.2 Progress along the lap (to find candidates and laps)
With a racing line: the AI line `content/tracks/<track>/[<layout>/]ai/fast_lane.ai`.

```
int32 version (7), int32 point_count, int32, int32
point_count × (float32 x, y, z, distance, int32 index)      20 bytes each
point_count × 18 float32 "details" (index 6/7 = distance to left/right edge)
```

Project every car frame on the line (`trackdata.track_car`): search near the
previous index, refine on the two segments, unwrap over laps (a car within
250 m behind the line at the start is on the grid → negative progress). Reject
a line where less than 60 % of the moving samples lie within 30 m of it (other
layout). The lap difference of a pair is `q = round(Δprogress / lap length)`.

CSP may offer a cheaper way (`ac.worldCoordinateToTrackProgress` or similar):
check the SDK; if it exists for arbitrary points, use it.

Without a racing line: progress = distance driven + grid offset (less exact;
lapped battles are then not detected).

### 6.3 Lead changes
From `along` with a dead band: a car leads once it is 3 m in front; the lead
change is placed at the last zero crossing before that. Unknown samples reset
the state. This is more reliable than progress-based overtakes without a
racing line (see 7).

### 6.4 Off track, contact, pit lane (without the .kn5 model)
- **Off track:** all four tyres dirty (min tyre dirt > 0) for ≥ 5 frames within 3 s.
- **Contact:** sudden speed loss within 7 frames (~0.2 s): ≥ 12 km/h without
  brake (brake < 40) or ≥ 30 km/h regardless, from ≥ 40 km/h; one event per
  second.
- **Pit lane:** not known from the file without the model; a pit stop ends a
  battle because the car stops (< 15 km/h). Live, CSP may know
  `car.isInPitlane`; use it for the live view if available.

---

## 7. Overtakes

Reference: `overtakes.py`. Per pair, follow `e = Δprogress - q·L` (q = nearest
lap multiple). An overtake is when e goes from clearly negative to clearly
positive (dead band 3 m), placed at the last zero crossing, only between cars
that were within 60 m. q ≠ 0 → **lapping**. Notes: lapping, overtaker off
track, passed car off track, contact (within ±3 s).

**Known weakness:** without a racing line the progress estimate drifts (a car
on the outside of a hairpin drives more metres) and false overtakes appear. In
the app, prefer the lead changes of 6.3 (they are measured on the road), or
keep an overtake only when a lead change confirms it within 3 s.

---

## 8. Battles

Reference: `battles.py` (`find_battles`, `_pair_battles`, `_phases`,
`_group_runs`, `_summarise`, `_start_end`).

### 8.1 Settings (defaults)

| Setting | Default | Meaning |
|---|---|---|
| close_s | 1.0 s | gap that counts as a real fight |
| battle_s | 2.0 s | the battle goes on while the gap stays within this (pause) |
| max_pause_s | 20 s | longest pause before the battle has ended |
| min_close_s | 5 s | least close time in total |
| min_s | 0 s | smallest gap that counts (0: side by side counts) |
| show_lapping | on | keep battles with a lapped car (marked) |

### 8.2 The start
At the start the whole field is close. The start is its own entry, from the
moment the field moves until **no group of 4 or more cars is within battle_s
of each other** (checked from 5 s after the start), or at the latest until the
**leader finished lap 1** (120 s without lap data). Normal battles are only
searched after it. The user decided against a fixed 30 s limit.

**Show above the list** from when battles are searched and why, e.g.
"Battles are searched from 2:11.6 on. At the start (1:00.8) the field drives
too close together: it stayed together until the leader finished lap 1 at
2:11.6." (or "at 0:48.3 it had broken up …"). Clicking it jumps there.

### 8.3 Battle of two cars (duel)
1. It starts at the first sample with min_s ≤ |gap| ≤ close_s.
2. It goes on while |gap| ≤ battle_s. Samples above close_s are pause; a pause
   longer than max_pause_s ends it.
3. It also ends when the gap goes over battle_s, or is unknown for more than 1 s.
4. It runs from the first to the last close sample, and counts only with
   ≥ min_close_s close time in total.

**Phases:** split into close / pause runs. Pauses shorter than 1.5 s belong to
the close phase around them. Per phase: min/max gap and side-by-side time.

**Numbers per battle**
- close time, red time (gap < 0.2 s or side by side), side-by-side time;
- min and mean gap (over the close samples);
- lead changes (6.3, including ±3 s around the battle);
- best moment (first side by side, else the smallest gap);
- start of every red stretch (for "next red");
- notes: lapping, contact, off track.

**Score** (per minute, so long battles are not on top only for being long):
`(close + 2·red + 3·side) / max(0.5, duration in minutes) + 10 · lead changes`.

### 8.4 Trains (groups of 3+ cars)
In a tight field (online TCR race, 30 cars) everybody is close to somebody;
joining pairs transitively produced one 17-minute "battle". Rules that work:
- A **train** is a stretch where the **same** 3 or more cars are linked by
  running duels (connected components of the duels active at that moment). A
  car joining or leaving starts a new train. It needs ≥ min_close_s.
- Duels stay the basis. A train lists every duel that runs during it.
- A duel that lies ≥ 50 % inside one train is only shown under it; longer
  duels also get their own row (same tick/selection).
- Duels that only partly overlap a train get the note "train with A, B, C +N"
  (each name once); the exact stretches go in the details.
- Selecting a duel inside a train focuses only those two cars.

### 8.5 List
- **Rows:** the start first, then trains and duels together, sorted by score
  (other sorts: time, length, close time). A train opens into its duels, and a
  duel opens into its phases.
- **Columns:** time from–to, length, cars, lap(s), close time, gap min/mean,
  side by side, lead changes, score, notes.
- **Filter** on a driver.
- **Settings changes** re-run only the detection, not the measurement (keep
  the measured gaps).
- **Click** on a row: jump to the start of the battle or phase and focus the
  chaser.
- **Buttons:** "Best moment", "< Previous red" and "Next red >" (the last
  wraps around).
- **Camera in a battle:** follow the chaser of the closest pair. Switch only
  when another car is the chaser for 1 s, and at most every 3 s.

---

## 9. Test results from the Windows program (for comparison)

The small test replay in the OvertakeFinder repository
(`AC_051126-161001_R_dw_gillet_vertigo_td_trackhill_.acreplay`: 6 cars,
3:33, 2 laps, no racing line in the test setup):
- Start 0:14.7–0:33.8 (the field broke up).
- Train Henk Gillis / Renaud Kuppens / Akiruo 0:33.9–0:48.5 with side by side
  at 0:36.0, where Akiruo gets past Renaud and then Henk (0:36.8).
- Renaud Kuppens vs Bernt Grøndal 0:52.4–2:16.9: never closer than 13 m.
  Without a racing line, the progress-based overtakes at 1:27.8 / 1:31.5 are
  false.
- The measured gaps are the same with and without a racing line.

Use it as a regression check for the Lua port: `python battles.py <replay>` in
the OvertakeFinder repository prints the full list.

---

## 10. CSP Lua app basics (from the existing app)

- **Folder:** `assettocorsa/apps/lua/<AppName>/` with `<AppName>.lua` and `manifest.ini`.
- **manifest.ini:** `[ABOUT]` (NAME, AUTHOR, VERSION, DESCRIPTION), `[CORE] LAZY = NONE`,
  `[WINDOW_...]` with ID, NAME, FUNCTION_MAIN, SIZE.
- **UI:** immediate mode (`ui.text`, `ui.button`, tables …), drawn every frame
  in `windowMain`. Keep every frame cheap: do the heavy work in slices
  (`script.update` / coroutines) and only draw from the results.
- **Useful calls:**
  - `ac.getSim()` for the replay state and time;
  - `ac.getCar(i)` for the live car data;
  - `ac.focusCar(i)` to follow a car;
  - `ac.INIConfig.load` to read race.ini;
  - `io.load` and `io.scanDir` to read files;
  - `JSON.parse` for JSON.

  Guard calls that may not exist with `pcall`, and show a clear message with
  the CSP version when something is missing.

---

## 11. CSP API found in the Lua SDK (checked against the user's SDK files)

From `extension/internal/lua-sdk/ac_apps/lib.lua` of the user's CSP install:

| Need | API |
|---|---|
| Jump in the replay | `ac.setReplayPosition(frameIndex, playCounter)`: 0-based frame, `playCounter` 0–1 is the transition between frames |
| Replay state | `sim.isReplayActive`, `sim.replayCurrentFrame` (0-based), `sim.replayFrames`, `sim.replayFrameMs`, `sim.replayPlaybackRate` |
| Replay file | `ac.getReplayFilename()`: full file name when AC was launched in replay mode, else `nil` (then use race.ini, section 3) |
| Replay jumped | `ac.onReplay(function(event) end)` with event `'start'`, `'stop'` or `'jump'` |
| Follow a car | `ac.focusCar(index)`, `sim.focusedCar` |
| Progress along the AI line | `ac.hasTrackSpline()`, `ac.worldCoordinateToTrackProgress(vec3)` (−1 without a spline), `ac.worldCoordinateToTrack(vec3)`, `sim.trackLengthM` |
| Car data | `car.splinePosition`, `car.lapCount`, `car.speedKmh`, `car.isInPitlane`, `car.isActive`, `car.distanceDrivenSessionKm`, `ac.getDriverName(i)` |
| Reading files | `io.loadAsync(path, cb)` (does not block the frame), `io.load`, `io.fileSize`, `io.fileExists` |
| Timing | `os.preciseClock()` |

**Tested in the game by the user (proof of concept 0.1, online TCR replay at Curitiba,
30 cars of which 15 with data, 55,383 frames, 537 MB):**
- `ac.setReplayPosition` jumps, and `ac.focusCar` follows the chosen car after the jump.
- `ac.getReplayFilename()` gives the full path of the replay.
- Reading the whole file with `io.loadAsync` took 176 ms, the car list 1 ms.
- Car N in the file is car N in the game (15 of 15 cars with data had the same driver).
- **`car.lapCount` does not count laps for online cars in a replay** (only the car that
  recorded the replay has laps; the others stay on lap 1). Counting line crossings while the
  replay plays breaks at every jump. So the lap of every car comes from the replay file:
  positions at every 3rd frame → `ac.worldCoordinateToTrackProgress` → unwrapped over the laps
  (`replayfile.unwrapProgress`); live, the lap is `round(fileProgress - splinePosition)` and the
  position within the lap is the game's `splinePosition`.

### 11.1 Live sessions (version 0.3)

Found by the user online: after the switch from qualifying to the race the order was wrong
(they finished 11th and the app showed them 1st or 2nd). Cause: the per-car lap correction was
never cleared live, so the drop of every lap count to 0 at the new session, and teleports to
the pits, left a different error per car. Now:
- every car has its own lap counter: it starts from the game's lap count (−1 on the grid
  behind the line: race not started, or almost no distance driven), counts line crossings
  itself (spline > 0.8 → < 0.2 and back), and live takes the game's count again when they
  differ away from the line (spline 0.1–0.9). In replays the game's count is not used for this.
- it is cleared on `ac.onSessionStart`, a change of `sim.currentSessionIndex` /
  `sim.raceSessionType` (for CSP versions without the event), `ac.onReplay`,
  `ac.onCarJumped(-1, …)`, `ac.onClientConnected` and `ac.onClientDisconnected`.
- two views with a switch, default *On track* (order on the track, gaps in time and distance);
  *Lap times* orders by `car.bestLapTimeMs` (practice / qualifying classification).

### 11.2 Tower (version 0.4)

A second window (`[WINDOW_...] ID = tower`, `FUNCTION_MAIN = windowTower`) with only position,
livery icon, name and the gap to the car ahead (`+0.42`, `+1 LAP`, `PIT`), same data and colours
as the *On track* classification. Decisions with the user:
- the icon is the skin's `content/cars/<car>/skins/<skin>/livery.png`; when that file is missing,
  CSP's `carN::special::livery`;
- names: full name or initials (`src/names.lua`): first letter of every word, particles
  included (*Pieter van den Broek* → `PVDB`), one word → first three letters (`GRI`), only the
  first driver of a shared car, camel case splits (`YoungsterBen` → `YB`); equal initials get a
  number in car index order (`PS`, `PS2`), so a label stays with its car;
- both windows can be open; they are opened from the app bar (no switch button or hotkey);
- not on the photo: while `sim.isMakingScreenshot` the tower draws nothing and is closed with
  `ac.setWindowOpen('tower', false)`, then opened again (window ID to be confirmed in the game);
- never shows "finished" from the lap count alone (the mistake of the old BCast Python app,
  which froze the order once a car's lap count passed the race laps).

### 11.3 Tower feedback (version 0.5)

After the first test in the game:
- the right-click menu was opened once per row; now one menu for the whole tower
  (`ui.windowHovered` + right click → `ui.openPopup`), with full names / initials, the header and
  extra columns (gap to the leader, distance to the car ahead, lap, last lap, best lap, speed,
  car number), all kept with `ac.storage`;
- **teleport to the pits**: the pit box is often just before the line, so laps + spline put the
  car on top. A teleport (`ac.onCarJumped`, or more than 80 m between two updates of 0.1 s)
  keeps the car's last progress on the track until it is out of the pits and faster than
  30 km/h; it is shown as PIT. In the replay file a lap now only changes on a real crossing of
  the line (spline > 0.8 → < 0.2), not on a jump of more than half a lap. What happens after
  the car leaves the pits follows the game's lap count (whether AC credits the lap of a car
  that teleported is not known yet);
- the leader row is bright blue (`#1e88e5`);
- header: `LAP n/total` (total from `ac.getSession(i).laps` live in a race by laps), `LAP n` in
  replays, the session name in practice/qualifying; the race time: in replays from the moment
  the field starts moving (`replayfile.findStart`, same rule as battles.py: 14.7 s on the test
  replay, like the Windows program), live `sim.currentSessionTime` or the time left
  (`sim.sessionTimeLeft`) in timed sessions.

### 11.4 The time gap to the car ahead comes first (version 0.6)

The user missed the time gap (the most important number, to find photo moments in replays).
Three things could hide it:
- the time is distance / speed of the car behind, and was `-` below 15 km/h, e.g. when the game
  reports speed 0 in a paused replay. Now: in replays the speed from the replay file positions
  (`fileSpeedKmh`) when the game gives < 15 km/h, and the speed of the car ahead when the car
  behind is (nearly) stopped;
- the tower showed `PIT` instead of the gap: now the time stays, with a small PIT tag; only when
  no time can be estimated it falls back to the distance, then PIT or `-`;
- extra columns could push the interval out of a narrow tower: extra columns are only drawn
  when they fit next to the interval and a short name.

### 11.5 Tower column titles (version 0.7)

In the test the leader row said `Leader` in the interval column; with *Gap to the leader* on, the
interval column looked like the gap to the leader. Now the leader row is empty in that column
(the blue row shows the leader), and as soon as an extra column is on, a line with column titles
(`Interval`, `To leader`, `Distance`, `Lap`, `Last lap`, `Best lap`, `Speed`, `No.`) is drawn
under the header.

### 11.6 Relative window (version 0.8)

A third window (`ID = relative`, `FUNCTION_MAIN = windowRelative`), mostly for live driving,
like AC's own realtime app:
- order on the track, not in the race: `ds = spline(other) − spline(followed)` wrapped to
  −0.5…0.5 lap; ahead above (furthest at the top), behind below. A leader right behind on the
  track is shown behind with a negative gap;
- lap difference `round(Δprogress − ds)` (progress = the app's race progress, from the replay
  file in replays);
- time: the time the car behind needs to reach the car ahead (distance / speed, `estimateSeconds`);
  distance on the track; signs + ahead, − behind; rows coloured yellow/orange/red when close;
- name colours (user's choice): same lap white, a car laps behind blue, a car laps ahead green;
  the followed car blue when a car shown behind it is a lap or more ahead of it;
- settings with a gear icon (only while the mouse is over the window) or a right click: cars
  ahead and behind 1–5 each (default 3), race position, livery icon, full names or initials of
  at most 3 characters (`Names.uniqueInitials(drivers, 3)`), time and/or distance (at least one);
- cars in the pits are grey with `(PIT)`; hidden for photo-mode screenshots like the tower.

### 11.7 Relative window: colours, background, settings in the title bar (version 0.9)

After the first test: the lap colours did not stand out enough, so they are vivid now
(blue `#40c4ff`, green `#69f0ae` on the dark background) with a 4-pixel bar of the same colour
at the left of the row. The settings open from a gear icon in the title bar next to the
collapse arrow (manifest `FUNCTION_SETTINGS = windowRelativeSettings`, like CSP's own apps; the
key is not in the SDK files, to be confirmed), and still with a right click. New setting:
background opacity 0–100 % with `ac.setWindowBackground('relative', rgbm(…))`, or CSP's
default; the window ID is to be confirmed in the game (the CSP check tab lists the window
names CSP knows for this app).

### 11.8 Grid rule at the race start (version 0.10)

Bug found by the user in an online replay (Summit Point, 14 cars): a random car stood first
before the start and went to lap 2 at its first crossing. Cause: the grid rule (within 250 m
before the line → progress just below 0) was applied at the first sample of a car only. Online a
car first appears in the pits or garage and is then teleported to the grid; since 0.5 a teleport
does not change the lap, so a car whose first sample lay more than 250 m before the line kept
lap 0 on the grid, a whole lap ahead. Now `unwrapProgress(…, startSample)` applies the grid rule
at every sample up to the race start (`findStart`), and counts only real line crossings after it.
Test: `tests/test_unwrap.lua` (pits → grid → start, teleport after the start).

### 11.9 Gear icon fixed, gap mode in the relative window (version 0.11)

- The gear icon in the title bar needs **both** `FUNCTION_SETTINGS = …` and `FLAGS = SETTINGS` in
  the window section of manifest.ini (checked against CSP's own apps in
  `ac-custom-shaders-patch/app-csp-defaults`; 0.9 only had the function). Now on the tower
  (`windowTowerSettings`) and the relative window (`windowRelativeSettings`); a right click
  opens the same settings.
- The window ID for `ac.setWindowBackground` / `ac.setWindowOpen` is the `ID` of the manifest
  section (CSP's apps call `ac.setWindowBackground('main', …)`), so `tower` and `relative`.
- Background opacity for the tower too (`towerBgOpacity`).
- Relative window: *Gap to the followed car* (default, like AC's realtime app) or *Gap to the
  next car* (every car to its neighbour towards the followed car, like the tower). The user
  saw Si Woodc*ck → Grimbor 1.08 in the tower and Grimbor +1.45 in the relative window: the
  latter was the gap from the followed car (Gus Didier, +0.32 behind Si). The estimated times do
  not add up exactly because each uses the speed of its own car behind.

### 11.10 Relative window: pits, close colours, yellow driver (version 0.12)

After testing online (gear icon and background opacity work):
- *Hide cars in the pits* (`relHidePit`, default off): cars in the pit lane are left out before
  the ahead/behind lists and the gaps between neighbours are made, so only cars that are driving
  are shown;
- close-car colours (`relCloseColours`): `near` (default, the user's wish: only the car right
  ahead and right behind, by its gap to the followed car), `all` (every row, by the gap shown)
  or `off`;
- the followed driver is shown in yellow (`#ffd600`), like AC's own realtime app; a blue bar
  still shows when a car behind is a lap ahead.

The user also saw that the times are not always the same as AC's realtime app: ours are
estimates (distance / speed), see 6.1 for the exact measurement still to come.

### 11.11 Font size and auto size for the tower and the relative window (version 0.13)

- Font size per window (`towerFont`, `relFont`, 8–32, default 14) with `<` `>` buttons in the
  settings. The text of both windows is drawn with DirectWrite (`ui.dwriteDrawText`,
  `ui.measureDWriteText`, inside `ui.pushDWriteFont('Segoe UI')` … `ui.popDWriteFont()`), which
  takes any size; without it the normal UI font is used. Row height, icon and column widths
  follow the font size.
- *Auto size* per window (`towerAutoSize`, `relAutoSize`, default on): the window gets the size
  of its content with `ac.setWindowSizeConstraints(id, size, size)`: width from the longest
  name and the columns that are on, height from the rows shown (cars ahead/behind, cars in the
  race). The space around the content (title bar, padding) is the window size minus the
  available space at the start of the window function; the smallest value is kept so a
  temporary scroll bar does not make the window grow. Off: the constraints are released
  (80×40 … 4000×4000) and the user drags the window.

### 11.12 Relative window: clicking can be switched off (version 0.14)

Tested by the user in an online race. New setting *Click a name to follow that car*
(`relClickFollow`, default on): off, a click in the relative window does nothing, so no car is
followed by accident while driving. The rows stay invisible buttons, so a click does not
drag the window either.

### 11.13 Tyre compound column (version 0.15)

For endurance races: the tyre compound of every car, in all three windows (main window,
tower, relative), each with its own setting: icon (dark disc with a ring in the compound colour
and the short name in it, F1 style), letter (the short name in the compound colour) or off.
Data: `ac.getTyresName(i, -1)` (short name of the current set) and `ac.getTyresLongName(i, -1)`
(in the row tooltip). Colours: S red, M yellow, H white, SS purple, US/HS pink, I green,
W blue, other compounds grey. Whether replays keep the compound of online cars is not known yet.

### 11.14 Timing gaps (version 0.16)

The user saw that our gaps differ from AC's realtime app. The estimate (distance / current
speed of the car behind) jumps in braking zones. New default, setting *Time gaps: Timing /
Estimate* (`gapMethod`) in the main window and both gear menus, so the old method is one click
away:
- **Timing** (`src/timing.lua`): how long ago the car ahead was at the progress (laps +
  fraction) where the car behind is now. In replays from the progress arrays of the replay file
  (exact, also right after a jump); live from a ring buffer per car of (simulation time,
  progress), 2048 samples at 10 Hz ≈ 200 s, cleared on a new session or a replay jump. When the
  history does not go back far enough, the estimate is used.
- The clock for the live history is the simulation time (`sim.dt` summed): it stops while
  paused and follows replay slow motion.
- In the relative window the target is `progress(car ahead on track) − track distance`, so it
  works across laps as well.
- Side by side the car behind can be a little ahead in the file: then the gap is 0.

Checked: `tests/test_timing.lua` (a car exactly 1.5 s behind on a varying speed profile:
1.500 s from the history and from a file array; a lap behind: 90.000 s);
`tests/live_sessions.lua` (11 gaps exact, worst error 0.000 s); on the test replay at frame
4000 the five gaps match the Windows program's 3D path matching within 0.03 s
(0.916/0.912, 1.057/1.034, 1.535/1.547, 1.899/1.888, 1.010/0.983).

### 11.15 Flicker in the relative window fixed (version 0.17)

Seen by the user in a replay (video): the gaps in the relative window changed every screen
frame by ±0.03 s (one replay frame), the tower and main window did not. Cause: the relative
window recomputed its gaps every screen frame with the current replay frame, while the
progress values of the rows are updated 10 times a second, so the gap crept a frame further
every screen frame and jumped back at every update. Now the timing uses the replay frame of
the last classification update (`timingFrame`), and the relative window computes its list
once per update (`relativeCars` caches by update, followed car, pit setting and gap method).
Test: `tests/smoke_app.lua` (gaps unchanged between updates; 0.16 gave 1.518 → 1.608).

### 11.16 Pit stops, tyre laps and trend arrows (version 0.18)

For endurance races, in all three windows, each with its own setting:
- **Pit stops**: counted when a car leaves the pit lane after standing still in it (a
  drive-through does not count). **Tyre laps**: laps of progress since the last stop or change
  of compound. The game does not say whether tyres were changed at a stop, so every stop counts
  as new tyres. Counted from the moment the app sees the car (session start, replay jump).
  Main window: columns *Stops* and *Tyre laps* (checkbox); tower: extra columns; relative:
  `12L` and `2x` after the tyre icon.
- **Trend arrows**, only updated at the sector lines of the track (`sim.lapSplits`, thirds when
  unknown): when a car crosses a sector line, its gap to every car ahead on the track is stored
  (timing gap, like F1 at a timing loop); the trend is the change since its previous sector
  line. Arrow down = the gap got smaller, up = bigger; green = good for the driver it is shown
  for, red = bad; changes under 0.05 s get no arrow. Main window and tower: for the car behind
  in each row (gap to the car ahead). Relative: from the followed driver's point of view (a car
  ahead: closing in is green; a car behind closing in is red). The size of the change is only
  in the tooltip for now; how to show it is still to be decided with the user.

Tests: `tests/live_sessions.lua` (11 trends agree with which car is faster; a pit stop is
counted and resets the tyre laps from 7 to 0); `tests/smoke_app.lua` (all options on in all
windows on the test replay, arrows drawn).

### 11.17 Sector change shown for a few seconds (version 0.19)

Like pTracker and TV graphics: when a sector line is crossed, the gap is replaced for a few
seconds by the change since the previous sector line (`+0.23` / `-0.23`, the same sign as the
arrow), bright green (good for the driver) or red (bad) on a dark pill; then the normal gap
returns. Changes under 0.05 s are not shown. Relative window: on by default (`relSectorFlash`,
in place of the time, or of the distance when the time is off); tower: off by default
(`towerSectorFlash`, a full field flashes often). Duration per window 1–10 s, default 3
(`relFlashS`, `towerFlashS`), in the gear menus. Main window: only the tooltip. The moment is
the wall clock when the sector line was crossed.

### 11.18 Sector change: readable label (version 0.20)

From the user's test: red text on the dark label was hard to read. The label is now filled:
dark text on green (`#00c853`) or white text on red (`#e53935`).

Not changed, by the user's choice: a sector change of −46.57 s appeared for a car that passed
(lapped) the followed car in a practice replay. At a sector line the gap to every car ahead on
the track is stored, also to a car right behind (almost a lap ahead), so when such a car passes,
the change is about a lap time. Filters for this (only cars up to half a lap ahead, or ignoring
changes over 10 s) were tried and removed: in practice cars can be far ahead, and a real big
gain, for example from cutting the track, must stay visible.

### 11.19 Lap times from the replay file, REPLAY / LIVE in the tower header (version 0.21)

- Replays have no lap times for online cars, so `replayfile.lapCrossings` finds the moments a
  car's race progress reaches each whole lap (interpolated between samples); a lap is the time
  between two crossings. *Last lap* and *best lap* count only laps up to the current replay
  moment, so no time from later in the replay shows; laps under 10 s are left out. The game's
  own times (e.g. of the car that recorded the replay, and live) keep priority. Tooltip:
  "Lap times calculated from the replay file". The *Replay file* tab shows the best lap stored in
  the file (only cars that have lap times there) next to the calculated best lap, to check them
  in the game. The first lap from the start can differ a little when the zero point of the AI
  line is not exactly on the finish line. Test: `tests/test_laptimes.lua` (known laps of
  95.250 / 91.870 / 92.315 / 90.004 s come out within 0.001 s).
- The tower header shows **REPLAY** (light blue) or **LIVE** (red) next to the lap.

### 11.20 Sector label: the change or the gap at the line (version 0.22)

The user asked what the label shows, because it can be much bigger or smaller than the gap: it
is the *change* of the gap since the previous sector line. New choice per window, under *Show
the sector change* in the gear menu (`relFlashShow`, `towerFlashShow`): *the change* (default,
e.g. `-0.23`) or *the gap at the line* (the gap measured at the sector line, e.g. `+1.42`, like
F1 at a timing loop). The colour shows the trend in both cases (green good for the driver, red
bad); changes under 0.05 s still show no label.

### 11.21 Sector change after a pass (version 0.23)

The user saw −56.09 s for a car that had just been passed and was still right behind. As
expected in 11.18: before the pass the car right behind was almost a lap "ahead" on the track
(a gap of about a lap time), after it right ahead. Without a filter on the size (the user's
choice), the fix is to start the measuring again for that pair after a pass: when the track
distance to the car ahead jumped by more than half a lap between two sector lines (the car went
from just behind to just ahead, or back), the previous gap is dropped, so the first trend comes
at the next sector line. Cars far ahead (practice) and real big gains (cutting the track) are not
affected. Test: `tests/live_sessions.lua` (largest change after passes 13.0 s, a real closing
rate in that extreme test; version 0.22 gave 120.6 s).

### 11.22 Code split into modules (version 0.24)

The single `ACtionFinder.lua` (2,500 lines) is split into modules per subject and per window
(layout in the README), chosen by the user over three separate apps: one calculation of the
race and one set of settings for all windows, while a change to one window stays in its own
file. The modules run in one shared environment (`setfenv(1, App)`, with `App` falling back to
the environment of the main file): names defined at the top of a module are visible in the
others, exactly like the top-level locals of the single file before. The split was done
mechanically (top-level `local` dropped; no duplicate or global-shadowing names among the 182
top-level names) and changed no behaviour: the output of `tests/smoke_app.lua` and
`tests/live_sessions.lua` is identical line by line before and after, also with the main file
run in its own environment. When `setfenv` or a module is missing, the windows show the problem
instead of failing silently.

### 11.23 CSP 0.3.2: API calls of type cdata (version 0.25)

With CSP 0.3.2-preview67 the settings said "This CSP version cannot change the font size" and
"has no ac.setWindowBackground". The check `hasFunction` accepted only `type(...) == 'function'`;
CSP binds many calls straight to C code through LuaJIT's FFI, which are of type `cdata` (likely
the cause; not confirmed from the SDK). `hasFunction` now accepts anything callable: functions,
cdata, and tables or userdata with `__call` (compared by type, because a NULL cdata pointer
equals nil). DirectWrite is checked again while drawing. The *CSP check* tab lists the kind of
the API calls the windows need. Test: `tests/test_api_check.lua`.

### 11.24 Fuel and laps left (version 0.26)

For endurance races: litres in the tank (`car.fuel`) and the laps they last, in all three
windows, each optional (default off). Fuel per lap: `car.fuelPerLap` when the game gives it (only
the player's car, physics-only), otherwise measured from lap to lap (fuel at the line minus fuel
at the next line; refuelling, an increase of more than 0.5 l, starts again). Laps left under 6 get
a coloured label (user's choice): 5 and 4 yellow, 3 and 2 orange, 1 and 0 red. For other players
online and in replays the game probably gives no real value (AC may not send it, the replay frame
has no known fuel field): a value that stays exactly the same for 20 s while the car drives faster
than 30 km/h counts as unknown (`-`). Test: `tests/live_sessions.lua` (2.5 l per lap measured,
laps left within 0.05; a fixed value is unknown; colour thresholds).

### 11.25 Current lap and sector times (version 0.27)

Columns *Current* and *S1 … Sn* (as many as `sim.lapSplits` has; a 0 is added when the first
split is not at the line; thirds when the track has none) in the tower (extra columns) and the
main window (checkbox). Measured by the app for every car, not taken from the game (which has
no times for online cars in replays): live from the progress history of every car
(`Timing.timeAt` at every sector line), in replays from the replay file
(`sectorcalc.splitCrossings`, computed once after the laps, shown only up to the current moment).
F1 colours (`sectorcalc.colourFor`), decided when a sector is done and kept: purple = as fast as or
faster than anybody so far in that sector, green = own best, yellow = slower; times within
0.0005 s count as equal; per session live, from the start of the replay up to now in replays.
After the line the previous lap's sectors stay `sectorHoldS` seconds (default 3). Sectors faster
than 120 m/s on average (teleports) are left out. Tests: `tests/test_sectors.lua` (the user's
example of two cars and two sectors; crossings), `tests/live_sessions.lua` (exact sector times
and current lap at constant speeds; the fastest car purple, the others green),
`tests/smoke_app.lua` (replay: no sector from after the current moment).

### 11.26 Sectors start at the finish line, not at the zero of the AI line (version 0.28)

In the user's replay every car had an S1 of about 0.065 s and four sector columns. The first
sector line of that track (the finish line) lies a little after the zero of the AI line, and
0.27 added a line at 0 "because a lap starts at the line": a fake sector of a few metres. Now
the sectors are exactly the track's lines (`sim.lapSplits`), the lap and *Current* run from the
first of them (the finish line), and lines before it in the lap get +1 (finish at 0.998, then
1.30, 1.65), so they run upwards; `sectorcalc.splitCrossings` handles lines past 1. The colours
of those tiny fake sectors followed the rules (decided when done), which looked random because
the times were nearly equal. Tests: `tests/test_sectors.lua` (lines 0.02/0.40/0.70 and
0.98/1.30/1.65 give three sectors of the right length), `tests/live_sessions.lua` (finish line
after the zero: 3 columns, every sector exact).

### 11.27 Sector lines close together are merged (version 0.29)

At the start of the user's replay S1 was still 0.1–0.3 s with four columns: the track itself
seems to have two sector lines a few metres apart at the finish (not confirmed: the *CSP check*
tab now shows `sim.lapSplits` and the lines the app uses). `lapSplits()` keeps CSP's order (the
first is the finish line) but drops a line closer than 1 % of a lap (`SPLIT_MIN_GAP`, in either
direction around the lap) to a line kept before it. This also applies to the trend arrows, which
use the same lines. Test: `tests/live_sessions.lua` (0/0.002/0.33/0.66 → 0/0.33/0.66 and three
sectors without a tiny one; 0.998/0.0005/0.30/0.65 → 0.998/0.30/0.65).

### 11.28 The v2 replay format of CSP 0.3.2 (version 0.30)

CSP 0.3.2 records replays in a new format (OvertakeFinder `docs/v2-format.md`): the old header with
version 100, one empty frame per car, then zstd-compressed chunks. The app's own reader stopped at
"frame count 1", so in such replays everything that needs the replay file fell back to the live
data (order and laps wrong after a jump, no lap times of online cars, sectors lost after a jump, no
race time in the tower header). Both formats are supported now:
- v16: as before (`src/replayfile.lua` reads the file);
- v2: `replayfile.readHeader` reads the car list (version 100, one frame allowed, `info.v2`);
  the positions come from CSP's own reader, `ac.ReplayFile()` (LuaJIT cannot unpack zstd):
  `file:info().duration`, then `file:sample(car, t).position` for every car every ~90 ms (a whole
  number of replay frames), skipping samples with `connected == false`, in slices with a
  percentage (`startV2Job`); the arrays then go through the same lap job (laps, timing gaps, lap
  times, sectors, race start). Without `ac.ReplayFile` the app says it needs CSP 0.3.2.
- The API is used as the OvertakeFinder research app `ReplayDump` uses it; the CSP 0.3.2 SDK file
  was not available here.
Test: `tests/test_v2_replay.lua` with test data from `tests/make_v2_fixture.py` (the OvertakeFinder
reader, within millimetres of CSP's own values) on the user's Knockhill replay (15 cars, 27.8 min):
all cars read (482,040 sample() calls), lap counts within one and best laps within 0.26 s of the
reader's (the fake AI line of the test starts elsewhere than the finish line).
Later, for the overtakes/battles search: `file:events()` has teleports and contacts.

### 11.29 ac.ReplayFile() samples are read as C structs too (version 0.31)

In the game 0.30 said "ac.ReplayFile() gave no positions for any car": CSP opened the replay, but
the app only accepted a Lua table from `sample()`, and CSP's API returns a C struct (cdata). The
tower then fell back to the game's live laps (online cars stay on lap 1, the order wrong after a
jump: the user's car first, because it was the only one with a lap count). Fields are now read
with `pcall` from a table or a struct (`position`, else `pos`, else the sample itself if it has
x/y/z; `connected == false` still means no data). If still no car has positions, the message says
what `sample()` gave (type, fields, `position`). Test: `tests/test_v2_replay.lua` now fakes
`sample()` as a C struct by default (`table` as a third argument for the old fake); with the 0.30
code it fails with the user's message, with 0.31 all 15 cars are read.

### 11.30 v2 replays: disconnected drivers and returns to the pits (version 0.32)

From `ac.ReplayFile()` (src/app/replay.lua, `v2Extra`), next to the positions:
- **Connected state**: `sample().connected` per car and sample (also as a number), stored as a byte
  array (0 not known, 1 connected, 2 not connected); else `connected` / `disconnected` events.
  `v2Connected(car, t)`. A row is `disconnected` when that says false (or `car.isConnected == false`):
  grey, `OUT` in the tower interval, *Disconnected* in the main window, no gaps, at the bottom of
  the classification (in their order), left out of the relative window.
- **Teleports**: `file:events()` with a type containing `teleport` (field names tried: type / name /
  event / kind, car / carIndex / index, time / t, distance / dist). In the user's Knockhill replay
  (OvertakeFinder reader: 32 teleports) they are: every car to the grid at ~13 s (18–134 m), four
  glitches (305 km to 133,000 km, one bad sample), and back to the pits after the finish (8–376 m),
  with kind 1 only for the local car, so the kind is not used. A return to the pits is a teleport
  after the race start + 5 s (`lapData.startFrame`; without it nothing counts) of 3 m to 5 km. Per
  teleport `leftAt`: the first sample more than 30 m from where the car was 1 s after it, before its
  next teleport. `v2PitInfo(car, t)`: stands in the pits (teleport ≤ t, not left yet) → `row.pit`
  (`PIT`); left by t and crossed the finish line after leaving (car 19 drove around after the
  finish) → a pit stop, added to the live stops; a live pit-lane visit that started with a teleport
  is then not counted twice.
- The *Replay file* tab lists the event types and counts, the fields of the first teleport event,
  the cars with a connected state and the stops found, to check the guessed field names in the game.
Test: `tests/test_v2_replay.lua` with the real teleports of the replay (`make_v2_fixture.py` writes
`teleports.txt`) and car 15 disconnected from 1000 s in the fake: 500 s connected, nobody in the pits;
1200 s car 15 `OUT` and last, no stops (grid teleports and glitches excluded); at the end 11 cars in
the pits and no stops; a fake return at 700 s left at 760 s: `PIT` at 730 s, 1 stop at 800 s, 0 after
a jump back to 300 s, and a later one without a lap after it adds none.

### 11.31 Race start: lap 1 of AI cars, no stops at the start, tyre laps, faster fuel (version 0.33)

From the user's offline race against AI (0.32), three errors and their fixes in `src/app/race.lua`:
- **Lap 1, every AI car a lap back in the second half of the lap.** `carProgress` counts a car on
  lap 0 with spline > 0.5 as still on the grid behind the line (lap −1) before the start, and after
  the start when `distanceDrivenSessionKm` is less than half the spline (the app opened after the
  start). AC keeps that distance for the player's car only; AI cars have 0, so the rule hit every AI
  car in the second half of lap 1 and the live sync took that −1 over. The distance rule now needs a
  known distance (> 0).
- **A pit stop for every car at the start.** Cars on the grid count as "in the pits" (or come from
  the pits by a teleport) and drove out at the start. `raceNotStarted()` (live: race session and
  `isSessionStarted == false`; replays: before `lapData.startFrame`): nothing counts before the
  start, and a visit that began before it is no stop.
- **Tyre laps one apart between cars all race.** They were `floor(progress − progress at the stop)`,
  with the stop moment different per car (just before or after the line). Now line crossings since
  the stop / compound change / start: `max(0, floor(progress)) − fitLap` (the grid counts as 0).
- **Fuel per lap** from fuel used over distance driven instead of from line to line: from 0.2 lap
  after the reference (first value, refuelling) the average since then, from one lap on over the
  last lap (points every 0.05 lap); a progress jump (back > 0.01 lap, forward > 0.3 lap per update)
  restarts. 0.32 needed two crossings and the lap 1 error gave values like 69 laps left.
Test: `tests/race_start.lua` (24 cars, AI without distance, all "in the pits" on the grid): with the
0.32 code 5 checks fail (order in lap 1, stops at the start, first fuel estimate after 1.0 lap,
fuel off, a later real stop counted as 2); with 0.33 all pass (fuel first after 0.200 lap and always
within 3 %, tyre laps 1 for every car after lap 1, a real stop: 1 stop and tyre laps 0).

### 11.32 Order by best lap (setting *Order*) and fuel for the player's car (version 0.34)

- **Setting `order`** (stored, shared by the main window and the tower): `auto` (default), `track`,
  `best`. It replaces the main window's *On track / Lap times* (`settings.view`, not stored).
  `bestLapOrder()`: best for `best`; for `auto` when `currentSessionKind()` is practice (1),
  qualifying (2), hotlap (4), time attack (5) or "not a race" (−1).
- **Session type**: live `session.kind` (`sim.raceSessionType`). Replays (`replaySessionKind()`):
  the letter in the file name (`^AC_%d+%-%d+_(%u)_`: R 3, Q 2, P 1); otherwise, for a renamed
  file, `lapData.raceLike` from `ReplayFile.startSpread`: per car the first sample where it moves
  (≥ 15 km/h, no teleport); it is a starter when it stood still for at least 3 s of its data before;
  race when ≥ 70 % of the moving cars are starters within 8 s of the first starter; not known with
  fewer than 3 starters (a replay that begins in the middle of a session or of a long race).
  Checked: the v16 and v2 test races: 100 % within 8 s → race; the v2 race with the cars leaving
  36 s apart: 7 % → not a race; the v2 race from minute 9: 0 starters → not known.
- **Tower by best lap**: `bestLapRows()` gives proxies of `cls.timeRows` with `pos = timePos`,
  `bestMode = true` and no track gaps, gap colours or trends; `towerGap`: the leader's best lap,
  else `fmtLapDelta(bestAheadMs)`, '-' without a lap; *To leader*: `bestLeaderMs`. The header keeps
  the lap of the race leader; replays of practice/qualifying show the session name.
- **Fuel**: laps left use the app's own measurement for every car; `car.fuelPerLap` (the game's
  estimate for the player's car) is no longer used: in the user's race it gave less than one lap.
Tests: `tests/test_order.lua` (live qualifying / practice / race with every choice, replay file
names R / Q / P, renamed files with and without a clear start, the header, the tower by best lap:
order, leader time, differences, the car without a lap last, no colours, both windows draw),
`tests/test_start_spread.lua` (the four cases above), `tests/race_start.lua` (a game estimate of
75 l per lap for the player's car is ignored).

### 11.33 No lap or sector time over a teleport (version 0.35)

In the user's practice replay a driver teleported to the pits and drove over the line: the app
took the time since his previous crossing as a lap, 1:00.1 where the best real lap was 1:08, and
put him first by best lap. Lap times from the replay file did not check that the car drove the
whole lap.
- `ReplayFile.findBreaks(car, count, sampleS)`: stretches { from, to } (sample times) where a car
  jumped further than 30 m + 150 m/s × dt between two samples with data, or had no data for more
  than 1 s. Computed per car in the lap job (`lapData.breaks`).
- `brokenBetween(car, a, b)`: a break overlaps (a, b), so a line crossed during the jump itself
  breaks both laps (sectors) next to it. `fileLapTimes` and `computeReplaySectors` skip those laps
  and sectors.
- Live sectors: `markTeleport` (position jump or the game's event) stores `lastTeleportClock[car]`
  (simClock); a sector whose start is before and whose end is at or after it is skipped. Live lap
  times come from the game.
Tests: `tests/test_v2_replay.lua` (car 4 of the Knockhill data jumps 20 s ahead at 600 s: the
52.4 s lap over it is left out, best lap 68.13 s, no sector over the jump; the other cars keep their
laps), `tests/race_start.lua` (live, a car jumps 0.3 lap ahead: every sector exact; with the 0.34
code one sector of 30.8 s instead of 32.4 s).

### 11.34 First names and a car column (version 0.36)

For tracks where different cars drive together (Nordschleife):
- **Car column** in every window (settings `clsCar`, `towerCar`, `relCar`: `off` (default), `full`,
  `short`). Full: `ac.getCarName(i)` (else the car id). Short: `Names.shortCarName(name, brand)`:
  the name without `ac.getCarBrand(i)` in front, at most 14 characters (cut ones end in a dot).
  Main window: a column at x 250, the columns after it move 180 (full) or 110 (short) px; tower and
  relative: between the name and the tyre, as wide as the longest car with auto size, else a sample
  width, texts cut to fit (`fitText`). Refreshed with the other per-car data every 2 s (`tower.meta`:
  `carName`, `carShort`).
- **First names** (tower `towerFirstName`, relative `relFirstName`, with the existing `*Initials`
  as one three-way choice: `nameMenu`, `driverLabel`): `Names.firstName` = the first word of the
  first driver, tags left out; `Names.uniqueFirstNames`: equal first names get the first letter of
  the next word (`Philip S.`), then a number, in car index order.
Tests: `tests/test_names.lua` (first names, unique first names, short car names),
`tests/test_names_cars.lua` (draws the tower, the relative window and the main window with every
choice and checks the texts: first names, short and full car names, initials and full names still
right, no car column when off).

### 11.35 The brand as car column, and the gear (version 0.37)

- Car column choice `brand` (main window, tower, relative): `tower.meta.carBrand` =
  `ac.getCarBrand(i)`, else the first word of the car name. `carColumnOn`, `CAR_SAMPLES` (sample
  widths without auto size: `Trabant P 601 RS`, `P 601 RS`, `Lamborghini`).
- Gear (`row.gear` = `car.gear`: −1 reverse, 0 neutral, else the gear; `fmtGear`: R, N, 1 ...,
  '-' when not a number): main window checkbox *Gear* (`clsGear`, a column left of the tyre, the
  columns after it move 45 px), tower extra column *Gear* (`towerGear`). Not in the relative window.
Tests: `tests/test_names_cars.lua` (the brand in the three windows; gears R, N, 37 and none in the
tower and the main window, also ordered by best lap; no column when off).

### 11.36 Tower styles and the column list (version 0.38)

- **Style** (`towerStyle`): `tower` (all cars) or `positions` (the cars around one car). One window,
  not a separate one; each style has its own column list and interval choice.
- **Column list** (`towerCols`, `posCols`, text `id:1,id:0,...`): `car`, `tyre`, `interval` and the
  keys of `TOWER_EXTRAS`, in the order drawn from left to right after the name (position, livery
  icon and name stay on the left). `parseTowerColumns` drops unknown and double ids and adds missing
  ones (off); `moveTowerColumn` swaps with the neighbour (menu: CSP's `ui.arrowButton`, else a
  small button); `setTowerColumn`. On the first start of 0.38 `towerCols` is made from the settings
  of before (`towerCar`, `towerTyres`, the extra column switches; `legacyTowerColumns`); `posCols`
  starts as `tyre:1,interval:1`. `towerCar` / `towerTyres` remain the shared modes of the car and
  tyre column (full / short / brand, icon / letter). Without auto size the columns are taken in
  order while they fit next to a short name.
- **Positions** (`positionsRows`): the reference car (`posAround`: the followed car, or car 0 =
  the player's car), `posAhead` above and `posBehind` below it (shifted to keep the number of
  rows near the top or bottom), and with `posLeader` the leader on top with a line under it. The
  order is that of the classification shown (`bestLapOrder()`: by best lap or on track).
- **Interval to the followed car** (`towerGapTo` / `posGapTo` = `followed`, `towerGapTo(row, ref)`):
  on track `leaderS(ref) − leaderS(row)` (+ ahead, − behind), `±N LAP(S)` from the progress
  difference, the distance when a time is missing; by best lap `bestMs(row) − bestMs(ref)`; the
  reference row empty, by best lap its best lap. Gap colours, trend arrows and sector labels only
  with the gap to the car above.
Tests: `tests/test_positions.lua` (the list made from the old settings, separate per style, parse;
the gear column drawn right of the interval and left of it after moving it up; a column off is
not drawn; the rows around P7, P2, P12, 1 ahead / 2 behind, around my car; gaps + / − / empty,
`-1 LAP`, by best lap; both styles draw), `tests/test_names_cars.lua` and `tests/smoke_app.lua`
switch tower columns through the list.

### 11.37 Style button, own interval, relative positions, flashing blue bar (version 0.39)

From the user's test in a long online practice:
- **Own interval**: with *gap to the followed car* the reference car's own row shows `towerGap`
  (its interval to the car above), like every row of the tower style; it was empty (on track) or
  its best lap (by best lap).
- **Style button** in the tower header, next to `LIVE` / `REPLAY`: named after the other style
  (`Positions` / `Tower`), an invisible button over a light box; one click sets `towerStyle`.
- **Column order buttons**: CSP's `ui.arrowButton` did nothing in the user's game; plain text
  buttons `Up` / `Down` now, and the last move is shown under the list (`towerMoveInfo`).
- **Relative positions** (`relPosition`): `timePos` when the classification is by best lap, else
  `pos`, so the relative window shows the tower's positions (in the practice the order on the
  track, by laps driven, gave other numbers).
- **Flashing blue bar** (`relBlueFlash`, `relBlueFlashS` default 1.0 s, `blueFlashOn`): the blue bar
  of a car a lap or more down just ahead of the followed car (`laps < 0`, `ds >= 0`, gap under the
  limit), and of the followed car's own row when a car that will lap it (`laps > 0`) is behind it
  within the limit (not in the pits); drawn three times as wide, on and off at 3 Hz.
Tests: `tests/test_positions.lua` (own row = its interval, on track and by best lap; the Up button
moves a column and says so; the header button switches Tower → Positions → Tower; relative
positions by best lap and on track; blue flash on at 0.8 s and 0.7 s, off at 2.5 s and when off;
the relative window draws).

### 11.38 Fading title bar of the relative window (version 0.40)

The relative window stays open while driving; its title bar takes room and attention. CSP draws
the title bar itself, but has the window flag `FADING` (manifest `FLAGS = SETTINGS, FADING`): the
window fades (title bar and background) while it is not hovered or focused. Setting `relFade`
(default on); off: `ac.forceFadingIn()` every frame keeps it shown. `ac.forceFadingIn` and
`ac.windowFading` are listed in the *CSP check* tab. How fast and how far it fades is CSP's.
Test: `tests/test_positions.lua` (no `forceFadingIn` with the setting on, one call per frame with
it off; the manifest has the flag).

### 11.39 Row background in the relative window (version 0.41)

With the window background faded (or transparent) the names over the track were hard to read.
Setting `relRowBg` (opacity in %, default 50, 0 = off): rows without their own colour (not the
followed car, not a close-car colour) get `rgbm(0, 0, 0, relRowBg / 100)` behind them, drawn by the
app, so it stays when CSP fades the window. Slider under *Background* in the relative menu.
Test: `tests/test_positions.lua` (at 50 % six rows get the background, the followed car not; at 0
none).

### 11.40 Settings in tabs, tooltips everywhere, shared settings in one place (version 0.42)

The settings windows had become long lists (the user's screenshot: the whole screen high).
- `src/ui/controls.lua` (new module, after `src/ui/window`): `choiceRow` (a choice on one line with
  radio buttons, each with a tooltip; `get` / `set` for choices over two settings such as the names),
  `checkRow`, `stepperRow`, `sliderRow`, `tip`, `heading`, `sharedNote`, and the rows built from them:
  `nameRow`, `carRow`, `orderRow`, `gapMethodRow`, `flashRows`, `sectorRows`. They replace the menu
  items (`ui.menuItem`) of before (`nameMenu`, `carMenu`, `orderMenu`, `gapMethodSetting`,
  `sectorSettings`, `tyreSetting`, `flashSecondsSetting`, `autoSizeSetting`, removed).
- Tower settings (`towerMenu`): `ui.tabBar` with *View* (style, positions, names, order), *Columns*
  (the column list with a tooltip per column, `TOWER_COLUMN_TIPS`; car and tyre mode), *Gaps*
  (interval, trend arrows, sector label) and *Window* (header, font, auto size, background).
  Relative (`relativeMenu`): *Cars*, *Show*, *Gaps*, *Window*.
- The settings shared by all windows (order, time gaps, units, sector colours, previous lap stays)
  are in a new tab **Settings** of the main window (`drawSharedSettings`); the tower keeps *Order*
  in *View*; the others are no longer in the tower and relative menus (a line says where they are).
  The main window's classification tab keeps only its own columns and shows the time gap method and
  the order as a line. Its option tooltips were attached to the wrong check boxes; fixed.
- Relative: setting **Title line** (`relHeader`, default off): a line with the column names above the
  rows, at the x of each column (Pos, Driver, Car, Laps, Pit, Fuel, Left, Time, Dist).
- Font size is a counter with a tooltip (`fontSetting` uses `stepperRow`).
Test: `tests/test_settings_ui.lua` (the tabs of both settings windows and the main window; every
control of the three settings screens has a tooltip, found by recording each control and tooltip;
clicking choices sets the settings: names First, order Best lap, units Feet, relative gap to the next
car, blue flash + to 1.5 s; the relative title line on and off).

### 11.41 Overtakes, battles and stunts in the app (version 0.43)

The lists of SPEC sections 7 and 8, and the stunts of AC Overtake Finder (actions.py).
- `src/actions.lua` (pure Lua, tested outside the game): `findOvertakes` (overtakes.py: the
  along-track distance with the nearest lap multiple taken off crosses ±3 m; marks lapping, off
  track from the lowest tyre dirt, contact from a sudden speed loss), `pairGaps` (battles.py: the
  gap from the positions, the point of car a's path nearest to car b and when a was there; progress
  only for the search guess; side by side under 4 m along the path), `findBattles` (the start until
  the field broke up, duels, trains from `groupRuns` as in battles.py), `scoreOvertakes`,
  `findStunts` (jumps, two wheels, side, roof; after the finish half the score), `findAll`.
- Data: `ReplayFile.readPositions` now also reads per sample speed (velocity float16), brake, the
  lowest tyre dirt, the wheels in the air (load under 10 N) and the tilt (from the two tilt angles),
  checked identical to the Overtake Finder reader on 270 samples. New-format replays: speed from
  `sample().velocity`, brake, tilt from `sample().up` (no wheel load: no jumps or two wheels).
- `src/app/actionsjob.lua`: started when the lap job is ready, in slices of 4 ms with a percentage
  (`actionsData`). `src/windows/actions.lua`: the tab *Actions* (lists, filters, order, a click jumps
  3 s before the moment and follows the car). Settings `act*` (docs/SETTINGS.md).
- Checked against Overtake Finder with the same progress (`tests/make_actions_fixture.py`,
  `tests/test_actions.lua`): the v16 test race 9 of 9 overtakes, the start (14.67–33.75 s, broken up)
  and 10 of 10 duels and trains within 1 s; the user's Knockhill race (v2, 15 cars, 27.8 min) 245 of
  245 overtakes, the start and 69 of 69 battles, in 0.2 s of work, so it runs without a button.
  Stunts on made-up data (the test replays have none). `tests/test_v2_replay.lua`: the tab draws,
  sorting and filters, a click jumps 3 s before the pass and follows the overtaker.
- Not built: markers on CSP's own replay bar (the SDK available has no call for it).


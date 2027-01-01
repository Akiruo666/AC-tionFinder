# AC-tionFinder – settings

Every setting of the app, per window and per tab: what it does and how the choices differ.
Every setting also has a short explanation in the app when the mouse is over it. Settings are
kept between sessions (CSP `ac.storage`, in `Documents\Assetto Corsa\cfg\extension\state\lua`).

**Keep this file up to date:** every change that adds, removes or changes a setting also
changes this file (see `CLAUDE.md`). Version of the app this file describes: **0.43**.

The app has three windows, each opened separately from the app bar on the right:

| Window | Where the settings are |
|---|---|
| **AC-tionFinder** (main window) | tab **Settings** (shared by all windows), above the table in the tab *Classification* (columns of the main window), and above the list in the tab **Actions** (overtakes, battles, stunts) |
| **AC-tionFinder Tower** | gear icon in the title bar, or a right click on the tower: tabs **View**, **Columns**, **Gaps**, **Window** |
| **AC-tionFinder Relative** | gear icon in the title bar, or a right click on the window: tabs **Cars**, **Show**, **Gaps**, **Window** |

---

## Marks in all windows

| Mark | Meaning |
|---|---|
| `PIT` | The car is in the pit lane, or back in the pits after a teleport (ESC, garage) until it drives away. In replays of the new format (CSP 0.3.2) also right after a jump, from the replay's teleports (e.g. the cars standing in the pits after the finish). |
| `OUT` (tower), *Disconnected* (main window), grey row | The driver is not connected (online) at this moment: from the replay in the new format, or live online when the game says so (`isConnected`). These cars are at the bottom of the classification without gaps, and the relative window leaves them out. |

---

## Main window, tab Settings: shared by all windows

These are one setting each and count for every window. (Up to version 0.41 they were repeated in
the menus of the tower and the relative window.)

| Setting | Choices | What it does |
|---|---|---|
| **Order** | **Automatic** (default) / **On track** / **Best lap** | Order of the main window and the tower (the relative window always shows the cars on the track). *On track*: the order in which the cars drive now (laps + position in the lap), with the gaps on the track. *Best lap*: ordered by best lap, like a practice or qualifying classification; the tower shows the leader's best lap and for the others the difference in best lap to the car above (`+0.412`), *To leader* the difference to P1; cars without a lap time are at the bottom; no gap colours, trend arrows or sector labels. *Automatic*: best lap in practice, qualifying, hotlap and time attack, on track in a race and when the session type is not known. Live the game says the session type. In replays it comes from the letter in the file name (`AC_221226-223414_R_…`: **R** race, **Q** qualifying, **P** practice); for a renamed file from the replay itself: in a race at least 70 % of the cars start from standstill within 8 s of each other, in practice and qualifying they leave at different moments (a replay that begins in the middle of a session, with every car already driving, stays *not known*). Under the choice (and in the tower, tab *View*, where *Order* can be changed too) the app shows what *Automatic* chose and why. |
| **Time gaps** | **Timing** (default) / **Estimate** | How the time between two cars is measured. *Timing*: how long ago the car ahead was at the spot where the car behind is now, like race timing (F1 timing loops, but everywhere on the track). In replays from the replay file (exact, also right after a jump); live from the last ~200 s of driving, with *Estimate* as stand-in until that history is long enough. *Estimate*: distance / current speed of the car behind; reacts to braking and accelerating, so it jumps more (the method up to version 0.15). |
| **Units** | **Metres** (default) / Feet | Unit of the distances in all windows. With *Feet* the speed column of the tower shows mph. |
| **Sector colours (purple / green / yellow)** | on (default) / off | F1 colours of the sector times in the main window and the tower. See *Sector times* under *Colours*. |
| **Previous lap stays** | `-` `+` 1–10 s (default 3) | After the finish line, the sector times of the lap just finished stay this long before the new lap starts empty. |

---

## Main window, tab Classification

On top a line with the time gap method and the order now (changed in the tab *Settings*), then
the columns of the main window:

| Setting | Choices | What it does |
|---|---|---|
| **Tyres** | Icon (default) / Letter / Off | Tyre compound column. *Icon*: dark disc with a ring in the compound colour and its letter. *Letter*: only the letter in the compound colour. *Off*: no column. See *Colours* for the compound colours. |
| **Car** | **Off** (default) / Full name / Short name / Brand | A *Car* column right of the driver (the columns after it move to the right). *Full name*: the car's name from its `ui_car.json` (`Trabant P 601 RS`). *Short name*: without the brand, at most 14 characters (`P 601 RS`, `F2004`, `Giulia Quadri.`). *Brand*: only the brand (`Trabant`, `Ferrari`, `Alfa Romeo`; the first word of the car name when the car has no brand). Handy on tracks where different cars drive together (Nordschleife). |
| **Trend arrows** | on (default) / off | Arrow next to *Gap ahead*, updated at every sector line. See *Trend arrows* below. |
| **Pit stops and tyre laps** | on (default) / off | Columns *Stops* (times the car stood still in the pit lane) and *Tyre laps* (line crossings since the last stop, the change of compound or the race start, so every car has 1 after lap 1). Standing on the grid or in the pits before the race start is no stop. The game does not say whether tyres were changed at a stop, so every stop counts as new tyres. Counted from the moment the app sees the car (session start, replay jump). In replays of the new format (CSP 0.3.2) a **return to the pits** (a teleport after the race start, 3 m to 5 km) that the car drove out of again and after which it crossed the finish line also counts as a stop, from the replay, so it is still counted after a jump. |
| **Gear** | off (default) / on | Column *Gear* left of the tyre: the gear each car is in as the game gives it (`R` reverse, `N` neutral, `1`, `2` ...; `-` when the game gives none). |
| **Fuel** | off (default) / on | Columns *Fuel* (litres in the tank) and *Laps left* (laps the fuel lasts, coloured from 5 laps down, see *Fuel* under *Colours*). |
| **Current lap and sectors** | off (default) / on | Columns *Current* (time in the current lap) and *S1*, *S2* … (one per sector of the track). Colours and how long the previous lap stays: tab *Settings*. See *Sector times* under *Colours*. |

The main window always shows full names. Other tabs (*Jump test*, *Replay file*, *CSP check*)
have buttons, not settings: they test jumping in the replay, show the replay file with its cars
and lap times (stored and calculated best lap side by side), and list what this CSP version
offers. Clicking a row follows that car.

---

## Main window, tab Actions: overtakes, battles and stunts

In a replay, after the laps are read, the app finds every overtake, battle and stunt in the
replay file (in slices with a percentage, about a second for a long race). The rules are the
same as in AC Overtake Finder. A click on a row jumps to **3 s before** the moment and follows
the car (the overtaker, the car behind in a duel, the car of the stunt). Replay times are shown
as in CSP's replay bar.

| Setting | Choices | What it does |
|---|---|---|
| **List** | **Overtakes** (default) / Battles / Stunts | Which list is shown, with the number found. |
| **Order** | **Time** (default) / Score | In the order they happened, or the best ones first. |
| **Only the followed car** | off (default) / on | Only entries in which the car the camera follows takes part. |
| **Show** (overtakes) | **Lapping**, **Off track**, **Contact**, **During the start**: each on (default) / off | Which marked passes are shown. *Lapping*: one car is a lap or more behind. *Off track*: a car had all four wheels off the track around the pass. *Contact*: a sudden speed loss without braking (a hit). *During the start*: before the field broke up. Passes with a mark are shown grey. |
| **Show** (battles) | **Start**, **Trains**, **Duels**, **Lapping**: each on (default) / off | *Start*: from the start until the field broke up (no group of 4 cars within 2 s left), the leader finished lap 1, or 2 minutes. *Trains*: three or more cars linked by running duels. *Duels*: two cars. *Lapping*: battles with a lapped car. |
| **Show** (stunts) | **Jumps**, **Two wheels**, **On its side**, **On its roof**, **After the finish**: each on (default) / off | *Jumps*: all four wheels in the air for 0.2 s or more (upright, 20 km/h or more). *Two wheels*: both wheels of one side in the air for 0.5 s or more, leaning 15 degrees or more. *On its side*: leaning 70 degrees or more for 0.5 s. *On its roof*: 135 degrees or more. *After the finish*: stunts on the cool-down lap (half the score). Jumps and two wheels need the wheel load, which replays of the new format (CSP 0.3.2) do not have. |
| **Min score** | slider 0–100 (0 = all) | Hide entries with a lower score. |

**What is found and how it is scored**
- **Overtakes**: every time one car gets 3 m in front of another on the track (the nearest lap
  multiple taken off, so lapping is found too). Score: 4 per second side by side within 5 s of the
  pass, 1.5 per second close behind (1 s or less) in the 10 s before it, 10 when both brake hard,
  15 for a counter attack (passed back within 10 s), 15 for a pass for the lead, 8 into the top 3;
  minus 15 for lapping, 10 per car off the track, 5 for contact.
- **Battles**: a battle starts at the first moment the gap is 1 s or less, goes on while it stays
  within 2 s (a pause of at most 20 s over 1 s), and counts with at least 5 s close. Gaps are
  measured from the positions like race timing. Score per minute (at least 30 s): close time + 2 ×
  red time (under 0.2 s) + 3 × side by side time, plus 10 per pass.
- **Stunts**: jump 20 × air time + 0.5 × distance + 5 × height; two wheels 20 × duration + top
  speed / 10; on its side 40 (roof 60) + 2 per second (at most 30) + 10 when back on its wheels.

---

## Tower (AC-tionFinder Tower)

A minimal classification like on TV: header with lap and race time, then position, livery
icon and name, then the columns of your choice (by default tyre and interval, the gap to the car
ahead in the classification). The leader's row is blue.

The tower has two **styles**, each with its own column list:
- **Tower**: all cars.
- **Positions**: only the cars around one car in the classification (by position in a race, by
  best lap in practice and qualifying, see *Order*), like a compact standings view.

### Tab View

| Setting | Choices | What it does |
|---|---|---|
| **Style** | **Tower** (default) / Positions | Which cars the tower shows. Each style keeps its own *Columns* and *Interval* choice. The button in the tower header switches too. |
| **Around** | **The followed car** (default) / My car | *Positions* only: the cars around the car the camera follows, or always around your own car (in replays the car that recorded it). |
| **Cars ahead / Cars behind** | `-` `+` 1–10 (default 3 / 3) | *Positions* only: how many positions above and below that car. Near the top or the bottom of the classification there are more on the other side, so the number of rows stays the same. |
| **Show the leader** | on (default) / off | *Positions* only: the leader always on top, with a line under it, when he is not among the cars shown. |
| **Names** | **Full** (default) / First / Initials | *First names*: the first word of the name, tags like `[TCR]` left out (*Pieter van den Broek* → `Pieter`); equal first names get the first letter of the next word (`Philip S.`, `Philip V.`), and a number when that is still equal. *Initials*: first letter of every word, particles included (*Pieter van den Broek* → `PVDB`); one word → first three letters (`GRI`); only the first driver of a shared car; equal initials get a number per car (`PS`, `PS2`). Hovering a row shows the full name. |
| **Order** | | The shared setting (see *Main window, tab Settings*), here too to change it quickly. |

### Tab Columns

| Setting | Choices | What it does |
|---|---|---|
| **Columns** | per column **Up** / **Down** and on/off | All columns right of the name in the order shown (from left to right): *Car*, *Tyre*, *Interval* and the extra columns below. **Up** moves a column one place to the left in the tower, **Down** one to the right; the check box shows it. The last move is shown under the list (`moved: Gear up`). Position, livery icon and name stay on the left. Each style has its own list; on an update the *Tower* list starts from the columns you had. Without *Auto size* only the columns that fit next to a short name are drawn, in this order. |
| Extra columns: **Gear** (`R`, `N`, `1` ... as in the main window), **Gap to the leader**, **Distance to the car ahead**, **Lap**, **Last lap**, **Best lap**, **Speed**, **Pit stops**, **Laps on these tyres**, **Fuel**, **Laps of fuel left**, **Current lap**, **Sector times**, **Car number** | in *Columns* (default off) | Columns in the *Columns* list, with a title line as soon as one is on. Last/best lap in replays: for online cars calculated from the line crossings in the replay file (up to the current replay moment); a lap in which the car teleported (e.g. to the pits) or had no data for more than a second does not count. |
| **Car** | **Full** (default) / Short / Brand | What the *Car* column shows, as in the main window. |
| **Tyre** | **Icon** (default) / Letter | What the *Tyre* column shows. |

### Tab Gaps

| Setting | Choices | What it does |
|---|---|---|
| **Interval** | to the car above (default for *Tower*) / to the followed car (default for *Positions*; *Gap to my car* with *Around my car*) | *To the car above*: the gap to the car one place higher (as before). *To the followed car*: every row shows its gap to that car, `+` for cars ahead of it, `-` behind it (`-1 LAP` a lap or more), by best lap the difference in best lap (`+0.412` = slower); the car itself shows its own interval to the car above, like every row of the *Tower* style. Then no gap colours, trend arrows or sector labels (they belong to the gap to the car above). |
| **Trend arrows (at sector lines)** | on (default) / off | Arrow next to the interval. See *Trend arrows*. |
| **Show the sector change** | off (default) / on | For a few seconds after a sector line a green or red label replaces the interval. See *Sector label*. |
| … **Label** | **The change** (default) / The gap at the line | What the label shows. See *Sector label*. |
| … **for N s** | `-` `+` 1–10 s (default 3) | How long the label stays. |

Time gaps and sector colours: main window, tab *Settings*.

### Tab Window

| Setting | Choices | What it does |
|---|---|---|
| **Lap and race time** | on (default) / off | Header line, with a button to the other style (`Positions` in the *Tower* style, `Tower` in the *Positions* style: one click switches, without the menu): `LAP 7/15` (total live in a race by laps), `LAP 7` in replays (always the lap of the race leader, also ordered by best lap), the session name in practice/qualifying (also in replays: `QUALIFYING`, `PRACTICE`, or `PRACTICE / QUALIFYING` for a renamed file); **REPLAY** (light blue) or **LIVE** (red) next to it; on the right the race time (in replays since the field started moving) or the time left in a timed session. |
| **Font size** | `-` `+` 8–32 (default 14) | Text size of the tower; row height, icon and columns follow. |
| **Auto size** | on (default) / off | *On*: the window gets exactly the size of what it shows (longest name, columns that are on, number of cars). *Off*: drag the window to any size. |
| **Background** | slider 0–100 % opacity / **Default** | Opacity of the window background; *Default* = CSP's normal background. |

Clicking a row follows that car. The tower hides itself while CSP makes a screenshot (photo
mode).

---

## Relative (AC-tionFinder Relative)

The cars around the followed car **as they drive on the track now** (up to half a lap ahead
above, up to half a lap behind below), not in race order. A leader right behind you on the
track is shown below you, with a negative gap. The followed driver is yellow.

### Tab Cars

| Setting | Choices | What it does |
|---|---|---|
| **Cars ahead** / **Cars behind** | `-` `+` 1–5 each (default 3) | How many cars are shown above and below you. |
| **Hide cars in the pits** | off (default) / on | *On*: cars in the pit lane are left out, so only cars that are driving are shown (and counted for *Cars ahead/behind*). *Off*: they are shown grey with `(PIT)`. |
| **Click a name to follow that car** | on (default) / off | *Off*: a click in the window does nothing, so no car gets followed by accident while driving. |

### Tab Show

| Setting | Choices | What it does |
|---|---|---|
| **Names** | **Full** (default) / First / Initials | Like the tower, but initials are cut to at most 3 characters (`PVD`, `PVD2`) to keep the window small. |
| **Car** | **Off** (default) / Full / Short / Brand | A car column between the name and the tyre, as in the tower. |
| **Race position** | off (default) / on | `P4` in front of the name: the position in the tower's classification (by best lap in practice and qualifying, by position in a race, see *Order*), not the order on the track. |
| **Livery icon** | on (default) / off | The skin's `livery.png` in front of the name. |
| **Tyres** | **Icon** (default) / Letter / Off | Like *Tyres* in the main window. |
| **Laps on these tyres** | off (default) / on | `12L` after the tyre. |
| **Pit stops** | off (default) / on | `2x` after the tyre (number of stops). |
| **Fuel** | off (default) / on | Litres in the tank (`31.2 L`). |
| **Laps of fuel left** | off (default) / on | Laps the fuel lasts (`12.5`), coloured from 5 laps down, see *Fuel* under *Colours*. |

### Tab Gaps

| Setting | Choices | What it does |
|---|---|---|
| **Time** / **Distance** | both on (default) | The time and/or distance between the cars; at least one stays on. `+` for cars ahead, `−` for cars behind. |
| **Gap** | **To the followed car** (default) / To the next car | *To the followed car*: every row shows its gap to you (like AC's realtime app). *To the next car*: every row shows its gap to its neighbour towards you (like the tower): the cars shown add up to your gap. |
| **Close-car colours** | **Next to me** (default) / All cars / Off | Yellow/orange/red row backgrounds for close cars. *Next to me*: only the car right ahead and right behind, by their gap to you. *All cars*: every row, by the gap shown in that row (with *Gap to the next car* this also shows fights between other cars). *Off*: no colours. |
| **Flash the blue bar when lapping is close** | on (default) / off, … **closer than** `-` `+` 0.5–3 s (default 1.0) | The blue bar (see *Lap difference*) flashes, wider, when lapping is that close: on a car a lap or more down just ahead of you (you are about to lap it), and on your own row when a car that will lap you is right behind you (let it pass). The game shows its blue flag earlier; the flashing stands out in the last moment. |
| **Trend arrows (at sector lines)** | on (default) / off | Arrow next to the time, always from **your** point of view. See *Trend arrows*. |
| **Show the sector change** | on (default) / off | For a few seconds after a sector line a green or red label replaces the time (or the distance when the time is off). See *Sector label*. |
| … **Label** | **The change** (default) / The gap at the line | What the label shows. |
| … **for N s** | `-` `+` 1–10 s (default 3) | How long the label stays. |

Time gaps: main window, tab *Settings*.

### Tab Window

| Setting | Choices | What it does |
|---|---|---|
| **Title line** | off (default) / on | A line with the column names on top of the window: *Pos*, *Driver*, *Car*, *Laps*, *Pit*, *Fuel*, *Left*, *Time*, *Dist* (only those that are shown). |
| **Hide the title bar when not used** | on (default) / off | *On*: CSP fades the title bar and the background of the relative window while the mouse is not over it (CSP's `FADING` window flag), so only the cars stay in view while driving; move the mouse over it to see them again. The *Row background* keeps the names readable when it has faded. *Off*: the window stays as it was. Needs a CSP version with fading app windows; with an older one nothing changes. |
| **Font size** | `-` `+` 8–32 (default 14) | Text size; rows and icons follow. |
| **Auto size** | on (default) / off | *On*: the window takes the size of what it shows, so it grows and shrinks with *Cars ahead/behind*. *Off*: drag it yourself. |
| **Background** | slider 0–100 % / **Default** | Opacity of the window background. |
| **Row background** | slider 0–100 % (default 50 %; 0 = off) | A dark background behind every car without a colour (the followed car and cars with a close-car colour keep theirs), so the names stay readable when the window background fades (*Hide the title bar when not used*) or is transparent. |

The window hides itself while CSP makes a screenshot (photo mode).

---

## Colours and symbols

### Close cars (row background)
By the gap shown: **red** under 0.2 s or side by side (< 4 m), **orange** under 0.5 s,
**yellow** up to 1.0 s, **grey** up to 2.0 s, no colour above. Main window and tower: every
row by its gap to the car ahead. Relative: see *Close-car colours*.

### Lap difference (relative window)
Name colour and a bar at the left of the row: **white** on the same lap as you, **blue** a car
one or more laps behind you, **green** a car one or more laps ahead of you. Your own name turns
blue when a car shown behind you is a lap ahead of you (you are about to be lapped). With *Flash
the blue bar* the blue bar flashes when that car (or the car you are lapping) is closer than the
chosen seconds.

### Trend arrows
Updated only at the sector lines of the track (`sim.lapSplits`; three equal parts when the track
has none). The **direction** says what the gap did since the previous sector line: **▼ smaller**,
**▲ bigger**. The **colour** says whether that is **good (green)** or **bad (red)** for the
driver it is shown for. Changes under 0.05 s get no arrow.

| Window | Seen from | ▼ (gap smaller) | ▲ (gap bigger) |
|---|---|---|---|
| Main window, tower | the driver of the row, against the car right ahead **in the classification** | green | red |
| Relative, car **above** you | you, against that car | green (you close in) | red (it pulls away) |
| Relative, car **below** you | you, against that car | red (it closes in) | green (you pull away) |

The tower and the relative window often compare different pairs: the tower the car ahead in the
classification, the relative the cars around you on the track.

### Sector label
For a few seconds after a sector line: a filled label, **dark text on green** (good for the
driver, same rule as the arrows) or **white text on red** (bad). With *the change* it shows how
much the gap changed since the previous sector line (`-0.23`; can be much bigger or smaller
than the gap itself). With *the gap at the line* it shows the gap measured at the sector line
(`+1.42`, like F1 at a timing loop). There is no filter on the size of the change, so real big
gains (for example from cutting the track) show. Right after a pass between two cars, the
measuring for that pair starts again: the first label and arrow come at the next sector line.

### Sector times
*Current* is the time in the current lap; *S1*, *S2* … are the sectors of the current lap, as
many as the track has (`sim.lapSplits`; three equal sectors when the track has none). The lap
runs from the track's finish line (its first sector line) to the next. Lines closer than 1 % of
a lap to another line are dropped (some tracks have two lines a few metres apart at the
finish); the *CSP check* tab shows the track's lines and the ones used. A sector
shows as soon as the car crosses its end; after the finish line the lap just finished stays for
*Previous lap stays* seconds. Measured by the app for every car, live (from the last ~200 s of
driving) and in replays (from the replay file, only up to the current replay moment).

Colours, decided when the sector is done (as in F1, they do not change afterwards), within the
session (live) or from the start of the replay up to the current moment:
**purple** = as fast as or faster than anybody so far in that sector; **green** = as fast as or
faster than the driver himself so far, but not purple; **yellow** = slower than his own best.
Times within half a thousandth count as equal. A sector in which the car teleported (to the pits,
a reset) or, in replays, had no data for more than a second is left out, and so are sectors
faster than 430 km/h on average.

### Fuel
Litres from the game (`car.fuel`). Laps left = litres / fuel per lap, for every car (yours too)
measured from the fuel used over the distance driven (the game's own estimate for your car,
`fuelPerLap`, was at times far too high and is only shown in the *CSP check* tab): a first estimate
after a fifth of a lap (about 20–30 s), then over the last lap driven (refuelling, a replay jump
or a teleport starts the measuring again). Laps left under 6 get a coloured label: **5 and 4 yellow**, **3 and 2 orange**,
**1 and 0 red**. For other players online and in replays the game may give no real fuel value: a
value that stays exactly the same for 20 s while the car drives counts as unknown and shows `-`.
The *CSP check* tab shows `fuel`, `maxFuel` and `fuelPerLap` of the followed car.

### Tyres
**S** red, **M** yellow, **H** white, **SS** purple, **US/HS** pink, **I** green, **W** blue,
other compounds grey. Hovering a row shows the full name of the compound.

### Leader and followed car
Tower: the leader's row is **blue**; the followed car has a white frame. Relative: the followed
driver's row is lighter and the name **yellow**.

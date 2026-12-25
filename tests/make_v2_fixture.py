"""Writes test data for tests/test_v2_replay.lua from a v2 replay (CSP 0.3.2), using the reader of
AC Overtake Finder, which decodes v2 files to within millimetres of CSP's own ac.ReplayFile():sample().

    python tests/make_v2_fixture.py <OvertakeFinder checkout> <replay.acreplay> <output folder>

Output: info.txt (duration, interval, cars) and car<N>.bin per car with position data: float32
x, y, z every 30 ms from replay time 0, (0, 0, 0) where the car has no data; laps.txt with the laps
the reader finds per car (lap times in ms), to compare with; teleports.txt with the teleports the reader
finds (car, replay time in s, distance in m, kind), for a fake ac.ReplayFile():events().
"""
import os, struct, sys
sys.path.insert(0, sys.argv[1])
import acreplay

r = acreplay.load(sys.argv[2])
out = sys.argv[3]
os.makedirs(out, exist_ok=True)
with open(os.path.join(out, 'info.txt'), 'w', encoding='utf-8') as f:
    f.write('%d %.3f %s %s\n' % (r.version, r.interval_ms, r.track, r.layout))
    for c in r.cars:
        f.write('%d|%s|%s|%d\n' % (c.index, c.driver, c.model, 1 if c.has_positions else 0))
for c in r.cars:
    if not c.has_positions:
        continue
    with open(os.path.join(out, 'car%d.bin' % c.index), 'wb') as f:
        f.write(b''.join(struct.pack('<3f', *p) for p in c.positions))
with open(os.path.join(out, 'laps.txt'), 'w') as f:
    for c in r.cars:
        if c.has_positions:
            f.write('%d %s\n' % (c.index, ' '.join(str(ms) for ms in c.lap_times_ms)))
with open(os.path.join(out, 'teleports.txt'), 'w') as f:
    for car, frame, dist, kind in getattr(r, 'teleports', []) or []:
        f.write('%d %.3f %.3f %d\n' % (car, frame * r.interval_ms / 1000, dist, kind))
print('frames', min(c.frame_count for c in r.cars if c.has_positions), 'cars', sum(1 for c in r.cars if c.has_positions))

"""Writes test data for tests/test_actions.lua: the progress of every car (metres along the
track, as AC Overtake Finder's race model has it, every 3rd frame), and what Overtake Finder finds
(overtakes, battles), to compare the Lua port with.

    python tests/make_actions_fixture.py <OvertakeFinder checkout> <replay.acreplay> <output folder>
"""
import os, struct, sys
sys.path.insert(0, sys.argv[1])
import acreplay, analysis, overtakes, battles

r = acreplay.load(sys.argv[2])
out = sys.argv[3]
os.makedirs(out, exist_ok=True)
line, _ = analysis.choose_line(r, None)
model = analysis.RaceModel(r, line, None)
step = 3
count = (model.frames - 1) // step + 1
with open(os.path.join(out, 'progress.txt'), 'w') as f:
    f.write('%d %d %.3f %s\n' % (count, step, r.interval_ms, 'closed' if (line is not None and line.closed) else 'open'))
    for i in model.active:
        p = model.progress[i]
        f.write('%d %s\n' % (i, ' '.join('%.3f' % p[k * step] for k in range(count))))
ov = overtakes.find_overtakes(model)
res = battles.find_battles(model, ov)
with open(os.path.join(out, 'expected.txt'), 'w') as f:
    for o in ov:
        f.write('overtake %.2f %d %d %s\n' % (o.time_s, o.overtaker, o.passed, ','.join(o.flags) or '-'))
    dt = r.interval_ms / 1000
    f.write('start %.2f %.2f %s\n' % (res.start_frame * dt, res.start_end * dt, res.start_reason))
    for b in res.battles:
        if b.kind in ('battle', 'group'):
            f.write('%s %.2f %.2f %s\n' % (b.kind, b.start_s, b.end_s, ','.join(str(c) for c in sorted(b.cars))))
print('cars', len(model.active), 'samples', count, 'overtakes', len(ov), 'battles', len(res.battles))

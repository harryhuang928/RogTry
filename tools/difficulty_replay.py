"""Replay archived first encounters under current chapter scaling, preserving rolls and loadouts."""
import argparse
import json
import zipfile
from statistics import mean
from power_data import WORK, OUT, PREV, ARMS, check, panel, run, verify_panel, write


def records():
    with zipfile.ZipFile(OUT/'战力和预测明细.zip') as z:
        teams = json.loads(z.read('players.json'))
        foes = json.loads(z.read('opponents.json'))
        states = {(r['seed'], r['t']): r for r in map(json.loads, z.read('states.jsonl').splitlines())}
    with zipfile.ZipFile(PREV/'三组配对复盘.zip') as z:
        specs = {s['key']: s for path in z.namelist() if path.endswith('.jsonl')
                 for game in map(json.loads, z.read(path).splitlines()) for r in game['cases'] for s in [r['id']]}
    with zipfile.ZipFile(PREV/'逐场战力与胜负.zip') as z:
        rows = list(map(json.loads, z.read('matchups.jsonl').splitlines()))
    check(len(rows) == len(specs) == 6487, 'campaign coverage')
    for r in rows:
        s = states[r['seed'], r['t']]
        spec = specs[r['key']]
        f = foes[s['e']]
        check(all(f[k] == spec[k] for k in ('enemy', 'buffs', 'type', 'order')), r['key'])
        yield dict(key=r['key'], act=r['act'], row=r['row'], kind=r['kind'], label=r['enemy'],
                   before=[a[0] for a in r['trials']], buffs=f['buffs'], order=f['order'].get('kind', '')), [
                   (teams[s[arm]], f, spec['roll']) for arm in ARMS]


def report(rows):
    def rates(v, field):
        return ' / '.join(f'{mean(r[field][i] for r in v)*100:.1f}' for i in range(3))
    for act in range(1, 4):
        chapter = [r for r in rows if r['act'] == act]
        for start, end in ([(1,5),(6,8),(10,12),(13,15)] if act == 1 else [(1,8),(10,15)]) + [(16,16),(6,15)]:
            v = [r for r in chapter if start <= r['row'] <= end and
                (r['kind']=='elite') == ((start,end)==(6,15))]
            if v:
                print(act, start, end, len(v), rates(v,'before'), '->', rates(v,'after'), flush=True)


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument('--godot', default='godot')
    parser.add_argument('--workers', type=int, default=4)
    parser.add_argument('--seeds', type=int, default=240)
    parser.add_argument('--act', type=int, default=0)
    parser.add_argument('--kind', choices=['monster', 'elite', 'boss'])
    parser.add_argument('--from-row', type=int, default=1)
    parser.add_argument('--tag', default='current')
    opt = parser.parse_args()
    check(opt.tag.isalnum() and 1 <= opt.seeds <= 240 and 0 <= opt.act <= 3, 'invalid range')
    WORK.mkdir(parents=True, exist_ok=True)
    rows, trials = [], []
    for r, group in records():
        if opt.act and r['act'] != opt.act: continue
        if opt.kind and r['kind'] != opt.kind: continue
        if r['row'] < opt.from_row: continue
        if r['kind'] == 'monster' and int(r['key'][:4]) >= 5000 + opt.seeds: continue
        rows.append(r)
        trials.extend(group)
    check(rows, 'no encounters matched')
    # The panel runner writes 64-bit seeds as integers, but reads them as strings
    # to avoid rounding when Godot parses JSON numbers into doubles.
    # Keep the three teams for each foe together. Limit cached Godot resources
    # independently of the number of workers on the host.
    chunks = (len(rows) + 219) // 220
    jobs = []
    for i in range(chunks):
        batch = [trial for j in range(i, len(rows), chunks) for trial in trials[j*3:j*3+3]]
        jobs.extend(panel(batch, 300+i, 1))
    run(opt, 'power_panel', jobs)
    results = [None] * len(trials)
    for i in range(chunks):
        batch = verify_panel(300 + i)
        for arm in range(3):
            results[3*i+arm::3*chunks] = batch[arm::3]
    for i, r in enumerate(rows):
        r['after'] = [x[3] for x in results[3*i:3*i+3]]
        r['margin'] = [x[4] for x in results[3*i:3*i+3]]
        check(r['act'] != 1 or r['row'] > 5 or r['before'] == r['after'], ('opening mismatch', r))
    write(WORK/('curve-' + opt.tag + '.jsonl'), rows)
    report(rows)


if __name__ == '__main__':
    main()


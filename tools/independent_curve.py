"""Build the fixed-scale 48-station series and retain the raw reference battles."""
import json
import math
from statistics import mean
import zipfile

from power_data import OUT, WORK, check


def density(values):
    # Expected number per 50 rating points. Reflect both ends of the bounded scale.
    bandwidth = 48
    scale = 50 / (bandwidth * math.sqrt(2 * math.pi))
    result = []
    for x in range(0, 2001, 10):
        total = sum(math.exp(-.5 * ((x - z) / bandwidth)**2)
                    for y in values for z in (y, -y, 4000 - y))
        result.append(round(scale * total, 4))
    mass = (sum(result) - (result[0] + result[-1]) / 2) * .2
    check(abs(mass - len(values)) < .05, 'density integral')
    return result


def series():
    with zipfile.ZipFile(OUT/'战力和预测明细.zip') as archive:
        data = list(map(json.loads, archive.read('stations.jsonl').splitlines()))
    points = []
    for t in range(1, 49):
        chest = t % 16 == 9
        group = [r for r in data if r['t'] == t and (chest or r['enemy'] is not None)]
        def avg(k):
            return round(mean(r[k] for r in group), 3)
        row = dict(n=len(group), end=2000,
                   v=[avg('base'), None if chest else avg('enemy'), avg('actual')],
                   built=avg('built'))
        if chest:
            row['pre'] = [avg('pre_base'), None, avg('pre_actual')]
        row['curves'] = [density([r[k] for r in group]) for k in ('base', 'actual')]
        row['peak'] = max(map(max, row['curves']))
        points.append(row)
    check(sum(d['n'] for d in points if 'pre' not in d) == 6487, 'battle count')
    check(sum(d['n'] for d in points if 'pre' in d) == 667, 'chest count')
    (OUT/'曲线数据.json').write_text(json.dumps(points, separators=(',', ':'), allow_nan=False), encoding='utf8')


def archive_panels():
    groups = {'snap': range(5000, 5240, 4), 'profiles': range(12), 'stats': range(12)}
    groups['tests'] = groups['scores'] = [*range(20), *range(40, 60)]
    files = [WORK/f'{name}{i}.jsonl' for name, ids in groups.items() for i in ids]
    check(all(p.is_file() for p in files), 'missing simulation records')
    dest = OUT/'参照试打与快照.zip'
    with zipfile.ZipFile(dest, 'w', zipfile.ZIP_DEFLATED) as z:
        for path in files:
            z.write(path, path.name)
    with zipfile.ZipFile(dest) as z:
        check(len(z.namelist()) == 164 and z.testzip() is None, 'archive check')


if __name__ == '__main__':
    series()
    archive_panels()


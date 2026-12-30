"""Audit saved ratings, paired snapshots, holdout metrics and live prediction."""
import argparse
import json
import math
from statistics import mean
import zipfile

from power_data import ARMS, OUT, check, train
from power_predict import predict


def verify(godot):
    model = json.loads((OUT/'独立战力模型.json').read_bytes())
    audit = json.loads((OUT/'验证与逐站统计.json').read_bytes())
    with zipfile.ZipFile(OUT/'战力和预测明细.zip') as z:
        def rows(name):
            return list(map(json.loads, z.read(name+'.jsonl').splitlines()))
        players = json.loads(z.read('players.json'))
        enemies = json.loads(z.read('opponents.json'))
        states = {(r['seed'], r['t']): r for r in rows('states')}
        stations = {(r['seed'], r['t']): r for r in rows('stations')}
        predictions = rows('predictions')
    check(states.keys() == stations.keys() and len(stations) == 10720, 'coverage')
    fixed = {}
    chests = 0
    for key, state in states.items():
        point = stations[key]
        for field, uid in state.items():
            if field in ('seed', 't'):
                continue
            val = point['enemy' if field == 'e' else field]
            check(0 <= val <= 2000 and fixed.setdefault(uid, val) == val, (key, field))
        if key[1] % 16 == 9:
            chests += 1
            check('e' not in state and point['enemy'] is None, key)
            for arm in ARMS:
                pre = players[state['pre_'+arm]]
                post = players[state[arm]]
                before, after = set(pre['relic_ids']), set(post['relic_ids'])
                check(before < after and len(after-before) == 1 and
                      dict(pre, relic_ids=post['relic_ids']) == post, (key, arm))
    check(chests == 667 and len(predictions) == 6487*3, 'pairs')
    # Only the spirit form of 烛黎 can damage multiple enemies in these two squads.
    # In 5046 there is no such attack, even after transformation.
    for seed in (5143, 5187, 5046):
        row = stations[seed, 9]
        changed = row['actual'] != row['pre_actual']
        check(changed == (seed != 5046), ('cleave_mark', seed))
    held = [p for p in predictions if not train(p['seed'])]
    check(not set(model['trainSeeds']).intersection(p['seed'] for p in held), 'holdout')
    for key, field in [('gap', 'gapOnly'), ('full', 'prediction')]:
        loss = mean((p[field]-p['first'])**2 for p in held)
        check(math.isclose(loss, audit['validation']['all'][key]['brierFirst']), key)
    tactical = sorted((p for p in held if p['arm'] == 'actual'), key=lambda p: p['prediction'])
    risk = tactical[:math.ceil(.1*len(tactical))]
    check(len(tactical) == 1257 and sum(not p['first'] for p in risk) == 16, 'risk')
    check(sum(not p['first'] and p['prediction'] >= .5 for p in tactical) == 23, 'losses')

    def sample(t):
        state = states[5135, t]
        return dict(player=players[state['actual']], enemy=enemies[state['e']])
    a, b = sample(32), sample(33)
    check(a['player'] == b['player'] and a['enemy'] != b['enemy'], 'swap')
    def compare(data, t, arm='actual'):
        got = predict(data, model, godot)
        point = stations[5135, t]
        expected = {}
        if 'player' in data:
            expected['player'] = point[arm]
        if 'enemy' in data:
            expected['enemy'] = point['enemy']
        if len(expected) == 2:
            expected['winProbability'] = point['chances'][arm]
            expected['gapOnlyProbability'] = next(r['gapOnly'] for r in predictions
                if (r['seed'], r['t'], r['arm']) == (5135, t, arm))
        check(got.keys() == expected.keys() and all(
            math.isclose(v, expected[k], abs_tol=1e-7) for k, v in got.items()), (got, expected))
        return got
    compare(dict(player=a['player']), 32)
    compare(dict(enemy=a['enemy']), 32)
    one = compare(a, 32)
    compare(dict(a, player=players[states[5135, 32]['base']]), 32, 'base')
    two = compare(dict(b, first=0, wins=0, player=dict(b['player'], wins=0)), 33)
    (OUT/'战前输入示例.json').write_text(json.dumps(a, ensure_ascii=False, indent=2), encoding='utf8')
    print('verified', len(states), 'stations,', chests, 'paired chests,', len(held), 'validation predictions')
    print('same party, different enemies:', one, two)


if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    parser.add_argument('--godot', default='godot')
    verify(parser.parse_args().godot)


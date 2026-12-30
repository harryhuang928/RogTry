"""Compare three complete policies, always on the same fight and combat rolls."""
from collections import Counter, defaultdict
from pathlib import Path
import argparse, hashlib, json, math, zipfile
import power_wave as old
from decision_replay import (ARCHIVE, OUTPUT, HERE, load_games, initial, name, validate,
                             archived, verify_pair)
from four_replay import CACHE, before

def require(test,reason):
    if not test: raise ValueError(reason)

def equivalent(enemy,wins):
    # Inverse of the original paired logit scale. The half-win correction
    # keeps 0/4 and 4/4 finite. This is retrospective, never a prediction.
    return float(enemy)*2**(math.log((wins+0.5)/(4-wins+0.5))/6)

def records():
    games=load_games(ARCHIVE)
    replay=archived()
    with zipfile.ZipFile(OUTPUT/'三组配对复盘.zip') as z:
        require(z.read('source.sha256').decode()==hashlib.sha256(ARCHIVE.read_bytes()).hexdigest(),'wrong cohort')
        pairs=[json.loads(s) for f in sorted(z.namelist()) if f.endswith('.jsonl') for s in z.read(f).splitlines()]
    require(len(pairs)==len(games)==240,'campaign count')
    for g,r in zip(games,pairs):
        validate(g,r)
        for b,v in zip(initial(g),r['cases']):
            key=name(g,b)
            final=verify_pair(v,b,replay[key])
            seed=g['seed']
            t=(b['act']-1)*16+b['row']
            ix=old.record[seed,t]
            enemy=float(old.T[ix])
            trials=[v['base']['trials'],v['built']['trials'],final]
            scores=[equivalent(enemy,sum(a)) for a in trials]
            for a,s in zip(trials,scores):
                require(math.isclose(1/(1+math.exp(-6*math.log2(s/enemy))),(sum(a)+.5)/5),'wrong scale')
            require(0<enemy and math.isclose(scores[0]+(scores[1]-scores[0])+(scores[2]-scores[1]),scores[2]),'delta')
            require(len(final)==4 and set(final)<={0,1},'malformed trial')
            yield dict(key=key,seed=seed,t=t,act=b["act"],row=b["row"],kind=b["type"],enemy=b['label'],
                trials=trials,foe=round(enemy,4),original=round(float(old.S[ix]),4),
                equivalentPower=[round(x,4) for x in scores],gains=[round(scores[j+1]-scores[j],4) for j in (0,1)],
                reserves=set(v['built']['party'].values())!=set(b['party'].values()),
                unchanged=b['pattern']=='十字阵' and b['party']==v['built']['party'],
                tiers=[v[arm]['tiers'] for arm in ('base','built')],
                gear=[v[arm]['gear'] for arm in ('base','built')])

def summary(rows,which=(0,1,2,3)):
    # Count matched outcomes first. Do not subtract unrelated group medians.
    pairs=Counter(tuple(x[i] for x in r['trials']) for r in rows for i in which)
    n=sum(pairs.values())
    if not n: return dict(cases=0,n=0)
    wins=[sum(k[j]*m for k,m in pairs.items()) for j in range(3)]
    def flips(i,j):
        good=sum(v for k,v in pairs.items() if k[j]>k[i])
        bad=sum(v for k,v in pairs.items() if k[j]<k[i])
        require(good-bad==wins[j]-wins[i],'unpaired comparison')
        return [good,bad]
    up,down=flips(0,2)
    # The four rolls are repeated measures, not additional campaigns.
    both=wins[0]-down
    neither=n-both-up-down
    require(both>=0 and neither>=0 and both+up==wins[2],'crosstab')
    return dict(cases=len(rows),n=n,wins=wins,rate=[round(k*100/n,3) for k in wins],
        deltas=[round(100*(wins[j+1]-wins[j])/n,3) for j in range(2)],
        build=flips(0,1),formation=flips(1,2),both=both,up=up,down=down,neither=neither,
        baseBelow=sum(sum(r['trials'][0][i] for i in which)*2<len(which) for r in rows),
        baseTied=sum(sum(r['trials'][0][i] for i in which)*2==len(which) for r in rows),
        belowToAbove=sum(2*sum(r['trials'][0][i] for i in which)<len(which)<
                         2*sum(r['trials'][2][i] for i in which) for r in rows),
        triples={''.join(map(str,k)):v for k,v in sorted(pairs.items())})

def analyze(rows):
    require(len(rows)==len(set(r['key'] for r in rows))==6487,'first encounters')
    require(sum(r['trials'][2][0] for r in rows)==6382,'actual wins')
    require(all(r['trials'][1]==r['trials'][2] for r in rows if r['unchanged']),'identical layout')
    frames=[]
    for t in range(1,49):
        group=[r for r in rows if r['t']==t]
        require(len(group)==len(set(r['seed'] for r in group))==old.frames[t-1]['cases'],'station coverage')
        frames.append(dict(act=(t-1)//16+1,step=(t-1)%16+1,**summary(group)))
    require([j+1 for j,d in enumerate(frames) if d['n']==0]==[9,25,41],'empty stations')
    act_groups={}
    for act in range(1,4):
        current=[r for r in rows if r['act']==act]
        groups={'all':current,**{k:[r for r in current if r['kind']==k] for k in ('monster','elite','boss')}}
        act_groups[act]={k:dict(**summary(g),originalOnly=summary(g,(0,)),extraOnly=summary(g,(1,2,3)))
            for k,g in groups.items()}
        require([len(groups['boss']),sum(r['trials'][2][0] for r in groups['boss'])]==[[239,239],[221,206],[190,162]][act-1],'boss counts')
    enemies=defaultdict(list)
    for r in rows: enemies[str(r['act'])+'·'+r['enemy']].append(r)
    return dict(frames=frames,all=summary(rows),acts=act_groups,byEnemy={k:summary(v) for k,v in sorted(enemies.items())},
        oldAbove=sum(r['original']>r['foe'] for r in rows),
        oldMiss=sum(r['original']>r['foe'] and not r['trials'][2][0] for r in rows),
        afterSupply=summary([r for r in rows if r['act']==1 and r['row']>2 and r['kind']=='monster']),
        firstOnly=summary(rows,(0,)),extraOnly=summary(rows,(1,2,3)),
        sameFive=summary([r for r in rows if not r['reserves']]),swaps=summary([r for r in rows if r['reserves']]),
        identical=sum(r['unchanged'] for r in rows))

def fragment(frames,target):
    template=Path(__file__).with_name('decision_wave.html').read_text(encoding='utf8')
    require(template.count('/*FRAMES*/')==1,'template')
    target.write_text(template.replace('/*FRAMES*/',json.dumps(frames,separators=(',',':'),allow_nan=False)),encoding='utf8')

def examples():
    checks=json.loads((HERE/'examples.json').read_bytes())
    games=load_games(ARCHIVE)
    require(set(checks)=={'5055-2-02','5038-3-05','5059-2-15'},'example selection')
    with zipfile.ZipFile(OUTPUT/'三组配对复盘.zip') as z:
        for key,v in checks.items():
            seed=int(key.split('-')[0])
            game=games[seed-5000]
            battle=next(b for b in initial(game) if name(game,b)==key)
            recorded=next(g for g in map(json.loads,z.read(f'{seed-seed%4}.jsonl').splitlines()) if g['seed']==seed)
            default=next(r['built']['party'] for r in recorded['cases'] if r['id']['key']==key)
            source=(CACHE/f'in{(seed-5000)//10}.jsonl').read_bytes().splitlines()[1:]
            spec=next(s for s in map(json.loads,source) if s['key']==key)
            require(spec==dict(before(game,battle),check_seed=str(battle['roll'])),'stale example input')
            require(v['actual']==battle['party'] and v['default']==default and
                    sorted(default.values())==sorted(battle['party'].values()) and battle['pattern']=='十字阵','not a position-only comparison')
            require(v['original']==[int(battle['outcome']=='victory'),battle['actions']],'example mismatch')
            require(len(v['pairs'])==64 and all(len(p)==2 and set(p)<={0,1} for p in v['pairs']),'example pairs')
            v['wins']=list(map(sum,zip(*v['pairs'])))
    return checks

if __name__=='__main__':
    parser=argparse.ArgumentParser()
    parser.add_argument('--fragment',type=Path)
    parser.add_argument('--examples',action='store_true',help='Check the separate position-only case studies')
    opt=parser.parse_args()
    rows=list(records())
    report=analyze(rows)
    if opt.examples:report['examples']=examples()
    (OUTPUT/'逐关统计.json').write_text(json.dumps(report,ensure_ascii=False,allow_nan=False,indent=1),encoding='utf8')
    with zipfile.ZipFile(OUTPUT/'逐场战力与胜负.zip','w',zipfile.ZIP_DEFLATED) as z:
        z.writestr('matchups.jsonl','\n'.join(json.dumps(r,ensure_ascii=False,allow_nan=False) for r in rows))
    if opt.fragment: fragment(report['frames'],opt.fragment)
    print('paired',report['all'],'same layout',report['identical'])
    for act,g in report['acts'].items():
        for kind,d in g.items():
            print(act,kind,d['cases'],d['rate'],d['up'],d['down'],d['formation'])


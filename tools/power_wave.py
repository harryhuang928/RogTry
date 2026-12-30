"""RogTry | 240 recorded campaigns -> moving wave. No game state or new combat."""
import csv,json,zipfile,math,os
from collections import defaultdict,Counter
from pathlib import Path
os.environ["OPENBLAS_NUM_THREADS"]="1"
import numpy as np
BASE=Path(__file__).resolve().parents[3]/"outputs"
rows=list(csv.DictReader((BASE/'RogTry-four-models-240/首战预测.csv').open(encoding='utf-8-sig')))
def stage(b):return 16*(int(b['幕'])-1)+int(b['站'])
def key(b):return int(b['开局']),stage(b)
def zipdata(path):
    with zipfile.ZipFile(BASE/path) as z:
        for f in sorted(z.namelist()):
            if f.endswith('.jsonl'):
                yield from (json.loads(line) for line in z.read(f).splitlines()[1:])
games=list(zipdata('RogTry-selective-240/模拟原始记录.zip'))
data={(g['seed'],(b['act']-1)*16+b['row']):b for g in games for b in g['fights'] if b['attempt']==1}
assert len(games)==240 and len(rows)==len(data)==6487 and len(set(map(key,rows)))==6487
def profile(row,side):
    fields='总生命 较高攻击合计 速度合计 物防合计 魔防合计 大招倍率乘攻击合计 控制人数 续航保护人数 初始气势达百人数 解控与保护人数 治疗人数'.split()
    return {k:math.log1p(float(row[side+k])) if k in fields[:6] else float(row[side+k]) for k in fields}
def player(row,b):
    p=profile(row,'我方')
    for k in ('出战人数','晋升累计阶数','装备数','遗物数','锻印数'):p[k]=int(row[k])
    for member,x in b['builds'].items():
        p['role'+member]=1
        for item in x['items']:p['gear'+item]=p.get('gear'+item,0)+1
        for mark in x['marks'].values():p['mark'+mark]=p.get('mark'+mark,0)+1
    for rel in b['relic_ids']:p['relic'+rel]=1
    return p
def enemy(row,b):
    p=profile(row,'敌方')
    for k in ('attack','cover'):p[k]=b['order'].get(k,0)
    p['order'+row['号令']]=1
    p['foe'+b['enemy']]=1
    for k in b['buffs']:p['buff'+k]=1
    return p
def matrix(side):
    vals=[side(row,data[key(row)]) for row in rows]
    keys=sorted(set().union(*(v.keys() for v in vals)))
    x=np.array([[v.get(k,0) for k in keys] for v in vals],float)
    return (x-x.mean(axis=0))/np.maximum(x.std(axis=0),np.where(x.max(axis=0)<=1,.4,.01))

# Additive paired-comparison fit. Each recorded lineup faces its actual opponent.
# At 1,691 checkpoints, the same lineup also faced each of six common reference opponents twice.
P=matrix(player)
F=matrix(enemy)
m=len(rows)
idx=[];foes=[];wins=[];games_n=[]
for i,r in enumerate(rows):
    b=data[key(r)]
    assert int(r['首战获胜'])==(b['outcome']=='victory') and r['敌人']==b['label']
    idx.append(i);foes.append(0);wins.append(int(r['首战获胜'])+int(r['独立试打胜场']));games_n.append(1+int(r['独立试打场次']))
    if 'sample' not in b:continue
    margin=b['sample']['margins']
    for j in range(6):
        idx.append(i);foes.append(j+1);wins.append(sum(x>0 for x in margin[2*j:2*j+2]));games_n.append(2)
assert len(idx)==m+1691*6 and sum(games_n[:])==6487+27911+1691*12
one=np.eye(7)[foes]
X=np.column_stack((P[idx],-F[idx]*one[:,0:1],-one))
reg=np.r_[np.full(P.shape[1]+F.shape[1],16.),np.full(7,.05)]
coef=np.zeros(X.shape[1])
for step in range(60):
    s=X@coef
    prob=1/(1+np.exp(-np.clip(s,-35,35)))
    H=(X.T*(games_n*prob*(1-prob)))@X+np.diag(reg)
    move=np.linalg.solve(H,X.T@(wins-games_n*prob)-reg*coef)
    coef+=move
    if np.abs(move).max()<1e-8:break
else:raise ValueError('training did not converge')
A=P@coef[:P.shape[1]]
E=F@coef[P.shape[1]:-7]+coef[-7]
assert np.allclose(A-E,(X@coef)[np.array(foes)==0])
# 1000 = geometric mean of all first-battle teams. One doubling is six log-odds units.
power=lambda v: 1000*np.exp2(v/6)
S=power(A);T=power(E)
record={key(b):i for i,b in enumerate(rows)}
last={g['seed']:48 if g['cleared']==3 else (g['fights'][-1]['act']-1)*16+g['fights'][-1]['row'] for g in games}
assert sum(g['cleared']==3 for g in games)==177
prev={}
frames=[]
for t in range(1,49):
    values=[];foe=[];losses=0
    for seed in sorted(last):
        if t>last[seed]:continue
        ix=record.get((seed,t))
        if ix is not None:
            prev[seed]=S[ix];foe.append(T[ix]);losses+=int(rows[ix]['首战获胜']=='0')
        values.append(prev[seed])
    edges=np.arange(0,2250,50)
    counts=np.histogram(values,edges)[0].tolist()
    assert sum(counts)==len(values)
    frames.append(dict(act=(t-1)//16+1,step=(t-1)%16+1,n=len(values),cases=len(foe),mu=round(float(np.mean(values)),2),sd=round(float(np.std(values)),2),
        line=round(float(np.median(foe)),2) if foe else None,counts=counts,failed=losses))

assert sum(f['cases'] for f in frames)==6487 and sum(f['failed'] for f in frames)==105
assert [f['n'] for f in frames[15::16]]==[239,221,190]
assert [f['n'] for f in frames[::16]]==[240,239,210]
assert [i for i,f in enumerate(frames,1) if f['line'] is None]==[9,25,41]
if __name__ == "__main__":
    import argparse
    out=BASE/'RogTry-wave-240'
    out.mkdir(exist_ok=True)
    encoded=json.dumps(frames,separators=(',',':'),allow_nan=False)
    (out/'wave.json').write_text(encoded,encoding='utf8')
    template=Path(__file__).with_name('power_wave.html').read_text(encoding='utf8')
    assert template.count('/*FRAMES*/')==1
    fragment=template.replace('/*FRAMES*/',encoded)
    parser=argparse.ArgumentParser()
    parser.add_argument('--fragment',type=Path)
    opt=parser.parse_args()
    if opt.fragment:opt.fragment.write_text(fragment,encoding='utf8')
    print('48 stations, 45 with battles. Start / mid / final:',[(f['n'],f['mu'],f['line']) for f in frames[::16]])


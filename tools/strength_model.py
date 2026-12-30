"""RogTry score calibration. Python 3.10+ and NumPy. Read-only with respect to game state."""
from pathlib import Path
from collections import defaultdict
import argparse, csv, json, os, statistics
os.environ["OPENBLAS_NUM_THREADS"]="1"
import numpy as np

BASE=Path(__file__).resolve().parents[1]
METHODS={'fixed':'固定十字阵','five':'五人换位','selective':'换人换位'}
ORDERS={'iron':'铁甲','mirror':'镜阵','drum':'震鼓','triage':'回春','ward':'盾卫','':'无号令'}
BUFFS=dict(zip('rebirth impatience vitality damage initiative bastion fervor triage last_stand'.split(),'复生 忍无可忍 生命强化 伤害强化 先发制人 坚壁 战意昂扬 战地救护 孤军奋战'.split()))
KINDS={'monster':'普通','elite':'精英','boss':'首领'}
def stage(act,t):return '第'+'一二三'[act-1]+'幕'+KINDS[t]
def avg(a):return float(np.mean(a)) if len(a) else None
def q(a,v):return float(np.quantile(a,v)) if len(a) else None
def require(ok,msg):
    if not ok:raise ValueError(msg)

def read(folder,prefix,start,count):
    runs={}; bank=None
    for file in sorted(folder.glob(prefix+'-*.jsonl')):
        if not file.stem[len(prefix)+1:].isdigit():continue
        require(file.with_suffix('.err').is_file() and 'ERROR' not in file.with_suffix('.err').read_text(encoding='utf-8'), f'engine error {file}')
        lines=file.read_text(encoding='utf-8').splitlines()
        ref=json.loads(lines[0])['bank']
        if bank is None:bank=ref
        require(len(ref)==6 and ref==bank,'mixed anchors')
        for ln in lines[1:]:
            run=json.loads(ln); key=run['seed'],run['policy']
            require(key not in runs,'duplicate seed / method')
            runs[key]=run
    require(set(runs)=={(s,p) for s in range(start,start+count) for p in METHODS},'missing or unexpected runs')
    return [runs[k] for k in sorted(runs)], bank

def prepare(runs):
    fights=[]; probes=[]
    # Earlier exports used immediate elimination and did not record hearts.
    caps={r.get('max_hearts',1) for r in runs}
    require(len(caps)==1 and caps.issubset({1,3}),'mixed or unsupported run rules')
    for r in runs:
        seen=set(); last=(0,0)
        seq=r['fights']
        remaining=r.get('max_hearts',1)
        require(seq,'empty route')
        require(sum(b['type']=='boss' and b['outcome']=='victory' for b in seq)==r['cleared'],'wrong act count')
        for i,b in enumerate(seq):
            a,t,depth=b['act'],b['type'],b['row']
            require(remaining>0 and b['outcome'] in ('victory','defeat','draw'),'invalid battle result')
            require(1<=depth<=16 and t in KINDS,'invalid stage')
            if i and seq[i-1]['outcome']!='victory':
                require((a,depth)==last and all(b[k]==seq[i-1][k] for k in ('enemy','type','strength_order','buffs')),'changed encounter on retry')
                attempt+=1
            else:
                require((a,depth)>last,'invalid progression')
                attempt=1
            require(b.get('attempt',1)==attempt and b.get('hearts_before',1)==remaining,'invalid retry or heart count')
            last=a,depth
            require((t=='boss')==(depth==16),'invalid boss floor')
            require(len(b['buffs'])==len(set(b['buffs']))==dict(monster=0,elite=1,boss=3)[t],'buff count')
            checkpoint='开局补给' if (a,depth)==(1,1) else stage(a,t)
            measure=checkpoint not in seen and (checkpoint=='开局补给' or t!='monster' or depth>=6)
            require(('sample' in b)==measure, 'wrong sampling point')
            rec=dict(seed=r['seed'],policy=r['policy'],stage=checkpoint,act=a,row=depth,kind=t,enemy=b['label'],eid=b['enemy'],
                     order=ORDERS[b['strength_order']],buffs=[BUFFS[k] for k in b['buffs']],win=int(b['outcome']=='victory'),
                     draw=int(b['outcome']=='draw'),actions=b['actions'],overtime=int(b['overtime']),team=b['party'],pattern=b['pattern'],
                     grades=b['grades'],gold=b['gold'],relics=b['relic_count'],attempt=attempt,hearts=remaining)
            remaining-=1-rec['win']
            fights.append(rec)
            if not measure:continue
            seen.add(checkpoint)
            p=b['sample']; vals=p['margins']; replay=p['control']
            require(len(vals)==12 and all(-1.00001<=v<=1.00001 for v in vals),'invalid bank')
            require(replay['won']==rec['win'] and replay['draw']==rec['draw'] and replay['actions']==b['actions'],'replay mismatch')
            require(len(p['reroll'])==3 and len(p['health'])==2 and all(y in (0,1) for y in p['reroll']+p['health']),'invalid perturbation')
            old=b.get('without_position')
            require(old in [None,'victory','defeat','draw'] and b.get('without_rotation')!='error','invalid formation')
            y=[rec['win']]+p['reroll']
            rec.update(score=50+50*avg(vals), trial=avg(y), flip=int(len(set(y))>1), alt=int(old=='victory') if old else None,
                       lo=p['health'][0],hi=p['health'][1],medium=p['medium'],gear=p['gear'],seals=p['seals'],rolls=y,raw=vals,
                       boot1=50+50*avg(vals[::2]),boot2=50+50*avg(vals[1::2]))
            probes.append(rec)
        require('开局补给' in seen,'opening missing')
        require(r.get('hearts_left',remaining)==remaining and (remaining>0)==(r['cleared']==3),'incomplete ending')
    return fights,probes

def sigmoid(x):return 1/(1+np.exp(-np.clip(x,-35,35)))

def fit(x,y,pen):
    # Penalized binomial likelihood. One weight per naturally reached state.
    w=np.zeros(x.shape[1])
    for _ in range(60):
        p=sigmoid(x@w)
        u=np.linalg.solve((x.T*(p*(1-p)))@x+np.diag(pen),x.T@(y-p)-pen*w)
        w+=u
        if np.max(np.abs(u))<1e-8:return w
    raise ValueError('no convergence')

def calibration(probes):
    # Predict a fresh roll from only stage, or stage + independent test score,
    # or stage + score + visible enemies / strategy. All policies of one root
    # belong to the same fold. No actual fight metrics are features.
    n=len(probes)
    def matrix(labels):
        keys=sorted({t for row in labels for t in row})
        return np.array([[int(k in vals) for k in keys] for vals in labels],float),keys
    a,keys=matrix([[r['stage']] for r in probes])
    s=np.array([(r['score']-50)/10 for r in probes])[:,None]
    context,_=matrix([['o'+r['order'],'c'+r['medium'],'p'+r['policy'],'e'+r['eid']]+['b'+k for k in r['buffs']] for r in probes])
    y=np.array([r['trial'] for r in probes])
    held=np.array([r['seed']%5 for r in probes])
    res={}
    for key,x in [('stage',a),('power',np.hstack([a,s])),('context',np.hstack([a,s,context]))]:
        pen=np.full(x.shape[1],2.0)
        pen[:len(keys)]=0.05
        if key!='stage':pen[len(keys)]=0.2
        pred=np.zeros(n)
        for fold in np.unique(held):
            test=held==fold
            require(sum(~test)>0,'need multiple independent seeds')
            pred[test]=sigmoid(x[test]@fit(x[~test],y[~test],pen))
        for r,v in zip(probes,pred): r['cv_'+key]=float(v)
        loss=y*(1-pred)**2+(1-y)*pred**2
        bosses=np.array([r['kind']=='boss' for r in probes])
        res[key]={'brier':avg(loss),'boss':avg(loss[bosses]),'actual':avg([(r['win']-v)**2 for r,v in zip(probes,pred)])}
        if key=='power':
            w=fit(x,y,pen)
            res['slope']=float(w[-1]/10)
            res['offset']={g:float(b) for g,b in zip(keys,w)}
    return res

def pct(a):return [q(a,x) for x in [.1,.25,.5,.75,.9]]
def delta(r,k):return r[k]-r['win']
def summary(rs,seed=43):
    if not rs:return None
    strength=np.array([r['score'] for r in rs]);mu=float(strength.mean());sd=float(strength.std())
    left=1-avg([r['trial'] for r in rs])
    old=[r for r in rs if r['alt'] is not None]
    z=(strength-mu)/sd if sd>0 else np.zeros(len(rs))
    # Descriptive CDF discrepancy only. No normality-test p-value.
    cdf=np.array([statistics.NormalDist().cdf(float(t)) for t in sorted(z)])
    eq=np.arange(len(rs))/len(rs)
    gap=float(max(max(cdf-eq),max(eq+1/len(rs)-cdf))) if sd>0 else None
    groups=defaultdict(list)
    for r in rs:groups[r['seed']].append(r)
    vals=np.array([[len(g),sum(1-r['trial'] for r in g),sum(delta(r,'lo') for r in g),sum(delta(r,'hi') for r in g)] for g in groups.values()],float)
    rng=np.random.default_rng(seed)
    m=vals[rng.integers(0,len(vals),(1500,len(vals)))].sum(axis=1)
    intervals=np.quantile(m[:,1:]/m[:,:1],[.025,.975],axis=0).T.tolist()
    return dict(n=len(rs),roots=len(groups),mean=mu,sd=sd,quantiles=pct(strength),normal_gap=gap,skew=avg(z**3) if sd>0 else None,
        win=sum(r['win'] for r in rs),risk=left,tick=q(strength,left) if 0<left<1 else None,
        ci=intervals,flip=avg([r['flip'] for r in rs]),lo=avg([r['lo'] for r in rs]),hi=avg([r['hi'] for r in rs]),
        old=len(old),save=sum(delta(r,'alt')<0 for r in old),harm=sum(delta(r,'alt')>0 for r in old),
        actions=q([r['actions'] for r in rs],.5),overtime=sum(r['overtime'] for r in rs),
        half_gap=q([abs(r['boot1']-r['boot2']) for r in rs],.5),
        points=[[round(r['score'],3),r['trial'],r['seed'],r['enemy'],r['order'],r['win']] for r in rs])

def grouped(data,fn):
    items=defaultdict(list)
    for x in data:items[fn(x)].append(x)
    return items
def clears(runs):
    vals=[sum(r['cleared']>=act for r in runs) for act in (1,2,3)]
    return vals

def build(runs,bank):
    battles,probes=prepare(runs)
    cv=calibration(probes)
    bypol=grouped(runs,lambda r:r['policy'])
    ordered=['开局补给']+[stage(a,t) for a in (1,2,3) for t in KINDS]
    groups={}
    natural={}
    for po in [*METHODS,'all']:
        subset=[r for r in probes if po=='all' or r['policy']==po]
        group=grouped(subset,lambda r:r['stage'])
        groups[po]={g:summary(group[g]) for g in ordered}
        actual=[b for b in battles if po=='all' or b['policy']==po]
        natural[po]=[]
        for a in range(1,4):
            for t in KINDS:
                part=[b for b in actual if b['act']==a and b['kind']==t]
                natural[po].append([a,KINDS[t],len(part),sum(1-b['win'] for b in part),q([b['actions'] for b in part],.9)])
    pairs={}
    for x,y in [('fixed','five'),('five','selective'),('fixed','selective')]:
        roots={r['seed']:r['cleared'] for r in bypol[x]}
        d=np.array([[int(r['cleared']>=i)-int(roots[r['seed']]>=i) for i in range(1,4)] for r in bypol[y]])
        bd=np.random.default_rng(61).choice(len(d),(2500,len(d)))
        pairs[x+'-'+y]=[dict(gain=int((v>0).sum()),cost=int((v<0).sum()),ci=np.quantile(v[bd].mean(axis=1),[.025,.975]).tolist()) for v in d.T]
    data=dict(bank=bank,methods=METHODS,sections=ordered,groups=groups,natural=natural,cv=cv,pairs=pairs,max_hearts=runs[0].get('max_hearts',1),
        runs=len(runs),fights=len(battles),probes=len(probes),seeds=len(bypol['fixed']),start=min(r['seed'] for r in runs),
        roll_corr=float(np.corrcoef([[r[k] for r in probes] for k in ('boot1','boot2')])[0,1]),
        cleared={p:clears(g) for p,g in bypol.items()})
    data['boss']=[]
    for (a,eid),part in sorted(grouped([r for r in probes if r['kind']=='boss'],lambda r:(r['act'],r['eid'])).items()):
        info=summary(part)
        del info['points']
        info.update(act=a,name=part[0]['enemy'],eid=eid)
        data['boss'].append(info)
    return data,battles
def export(folder,data,battles):
    folder.mkdir(exist_ok=True,parents=True)
    with (folder/'逐战样本.csv').open('w',encoding='utf-8-sig',newline='') as file:
        w=csv.writer(file)
        header=('种子 策略 幕 站 类型 敌组 号令 增益 胜利 平局 行动数 超限 阵型 阵位与角色索引 品级索引 金币 遗物数 采样点 强度 通灵师 锻印数 穿戴数 原战及三次重掷 胜率 敌生命九折胜 敌生命加一成胜 沿用旧站位胜 留出预测进度 留出预测强度 留出预测含对局'.split()+['基准%d余量%d'%(i,j) for i in range(1,7) for j in (1,2)])
        retries=data['max_hearts']>1
        w.writerow(header+(['本关第几战','开战前爱心'] if retries else []))
        for r in battles:
            line=[r['seed'],METHODS[r['policy']],r['act'],r['row'],KINDS[r['kind']],r['enemy'],r['order'],'、'.join(r['buffs']),r['win'],r['draw'],r['actions'],r['overtime'],r['pattern'],json.dumps(r['team']),json.dumps(r['grades']),r['gold'],r['relics']]
            if 'score' in r:
                line.extend([r['stage'],round(r['score'],5),r['medium'],r['seals'],r['gear'],'/'.join(map(str,r['rolls'])),r['trial'],r['lo'],r['hi'],r['alt'],*[round(r['cv_'+k],6) for k in ('stage','power','context')],*r['raw']])
            else:line.extend(['']*(len(header)-len(line)))
            require(len(line)==len(header),f'expected {len(header)}, got {len(line)}')
            w.writerow(line+([r['attempt'],r['hearts']] if retries else []))
    data['buff_names']=BUFFS
    text=json.dumps(data,ensure_ascii=False,allow_nan=False,separators=(',',':')).replace('</','<\\/')
    template=Path(__file__).with_name('strength_view.html').read_text(encoding='utf-8')
    require(template.count('/*DATA*/')==1,'missing template data slot')
    (folder/'RogTry强度与难度.html').write_text(template.replace('/*DATA*/',text),encoding='utf-8')
    print('runs / fights / checkpoints',data['runs'],data['fights'],data['probes'],data['cleared'])
    print('calibration',data['cv'])
    print('paired',data['pairs'])
    for p,gs in data['groups'].items():
        print(p)
        for k,g in gs.items():
            if g is None:continue
            print(k,g['n'],g['win'],'Q10/50/90',*[round(x,1) for x in g['quantiles'][::2]],'risk,CI,tick,flip,hp-,hp+,gap',*[round(x,3) if x!=None else '-' for x in [g['risk'],*g['ci'][0],g['tick'],g['flip'],g['lo'],g['hi'],g['normal_gap']]],'pairs',g['old'],g['save'],g['harm'])
    for g in data['boss']:print(g['name'],g['n'],g['roots'],g['win'],round(g['risk'],3),g['old'],g['save'],g['harm'])
    print('split half correlation',data['roll_corr'])

if __name__=='__main__':
    ap=argparse.ArgumentParser()
    ap.add_argument('--folder',type=Path,default=BASE/'.godot'/'strength')
    ap.add_argument('--output',type=Path,default=BASE/'.godot'/'strength-report')
    ap.add_argument('--start',type=int,default=1200)
    ap.add_argument('--count',type=int,default=80)
    ap.add_argument('--prefix',default='hearts3')
    arg=ap.parse_args()
    export(arg.output,*build(*read(arg.folder,arg.prefix,arg.start,arg.count)))


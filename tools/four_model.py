"""Reproducible out-of-game models. Every campaign, including every retry, belongs to one fold."""
import os
os.environ['OPENBLAS_NUM_THREADS']='1'
os.environ['OMP_NUM_THREADS']='1'
import argparse, csv, json, hashlib
from collections import Counter,defaultdict
from pathlib import Path
from statistics import mean,median
import numpy as np
from four_replay import load_games,initial,name,before,CACHE,ROOT
from party_model import read_fights,predict
from strength_model import require,sigmoid

PARTS=['队伍','敌人','对阵','成长']
ORDER=['只看幕和关卡类型','加入队伍能力','加入敌人配置','加入双方克制与站位','加入成长记录','再用独立试打校正']
OMIT={'grades':'晋升','gear':'装备','marks':'锻印','relics':'遗物','earlier':'上一幕队伍'}
STATS=['hp','atk','speed','control','support','morale','magic','def','res','burst','protection','healers']
GROW=['people','tiers','gear','marks','relics']
def check_trials(arr,n):
    require(len(arr)==n and set(arr)<={0,1},'invalid trial list')

def read_cache(archive,folder):
    games=load_games(archive)
    require((folder/'input.sha256').read_text()==hashlib.sha256(archive.read_bytes()).hexdigest(),'archive changed')
    rows={}
    for idx in range(24):
        raw=folder/f'model{idx}.jsonl'
        require(not raw.with_suffix('.err').read_bytes().strip(),'Godot errors')
        records=[json.loads(l) for l in raw.read_bytes().splitlines()]
        expected=[(r,b) for r in games[10*idx:10*idx+10] for b in initial(r)]
        require(len(records)==len(expected),'missing records')
        for (game,b),record in zip(expected,records):
            key=name(game,b)
            require(record['key']==key and key not in rows and set(record['ally'])==set(b['party']),'mismatched lineup')
            require(record['audit']==[int(b['outcome']=='victory'),b['actions']],'replay mismatch '+key)
            n=16 if b['type']=='boss' else 3
            check_trials(record['trials'],n)
            if n==16:
                require(set(record['without'])==set(OMIT)-{'earlier'} and len(record['reference'])==3,'incomplete probes')
                for a in record['reference']: check_trials(a,2)
                for a in record['without'].values(): check_trials(a,4)
                if b['act']>1: check_trials(record['earlier'],4)
            # No actual seed, audit data or outcomes in the feature function.
            rows[key]=record
    return games,rows

def profile(team):
    units=list(team.values())
    def has(u,kinds):
        return int(any(x in kinds for x in u['effects']))
    def count(*kinds): return sum(has(u,kinds) for u in units)
    values={k:sum(u[k] for u in units) for k in ('hp','atk','speed','def','res')}
    values.update(magic=sum(u['atk']*u['magic'] for u in units)/max(values['atk'],1),
                  burst=sum(u['atk']*u['power'] for u in units),morale=sum(u['morale']>=100 for u in units),
                  control=count('stun','ultimate_seal','spirit_seal','drain'),support=count('heal','cleanse','ward','shared_ward'),
                  protection=count('control_guard','cleanse'),healers=count('heal'))
    return values

def resources(x):
    return dict(people=len(x['party']),tiers=sum(min(g,2) for g in x['grades'].values()),
                gear=sum(len(v['items']) for v in x['builds'].values()),marks=sum(len(v['marks']) for v in x['builds'].values()),
                relics=len(x['relic_ids']))

def make_blocks(x,ally,foe,previous):
    p,e=profile(ally),profile(foe)
    order=x['order'].get('kind','')
    o=x['order']
    effects={s for u in ally.values() for s in u['effects']}
    base={'A'+str(x['act'])+x['type']:1,'depth':x['row']}
    player=dict(p)
    for idx in x['builds']:player['member'+idx]=1
    enemy=dict(e)
    enemy.update({x['enemy']:1,'order_'+order:1,'cover':o.get('cover',0),'amp':o.get('attack',0)})
    enemy.update({'buff_'+k:1 for k in x['buffs']})
    lane=int(o.get('slot',0))-1
    front=sorted(int(s) for s in ally if lane>=0 and (int(s)-1)%3==lane%3)
    leader=ally[str(front[0])] if front else None
    core=max(ally,key=lambda s:ally[s]['atk'])
    same_lane=int(lane>=0 and (int(core)-1)%3==lane%3)
    pair={'pattern_'+x['pattern']:1,'lane_core':same_lane,'front_core':int(bool(front) and int(core)==front[0]),
          'front_hp':leader['hp'] if leader else 0,'same_lane_people':len(front),
          'enemy_control':e['control']-p['protection'],'hp_ratio':np.log(p['hp']/max(1,e['hp'])),
          'pace':int(p['speed']>e['speed']),'hurt':e['burst']/p['hp'],'attack':p['burst']/e['hp'],
          'healing_counter':int('healing_block' in effects and (order=='triage' or e['healers'] or 'triage' in x['buffs'])),
          'armor':(1-p['magic'])*int(order=='iron'),'mirror':p['magic']*int(order=='mirror'),
          'pierce':int(order=='ward' and 'immunity_pierce' in effects),
          'stun':int(order=='drum' and bool(front) and p['protection']==0),
          'pressure':int('damage' in x['buffs'])*e['atk']/p['hp']}
    for row in range(3):
        own=[v for k,v in ally.items() if (int(k)-1)%3==row]
        opposing=[v for k,v in foe.items() if (int(k)-1)%3==row]
        if own and opposing:
            val=sum(u['atk'] for u in opposing)/sum(u['hp'] for u in own)
            pair['worst_lane']=max(val,pair.get('worst_lane',0))
            if (int(core)-1)%3==row:pair['core_pressure']=val
    current=resources(x)
    growth=dict(current)
    if previous:
        old=resources(previous)
        growth.update({'change_'+k:current[k]-old[k] for k in GROW})
        growth['new_members']=len(set(x['builds'])-set(previous['builds']))
        growth['changed_act']=int(x['act']!=previous['act'])
    for relic in x['relic_ids']:growth['relic_'+relic]=1
    for v in x['builds'].values():
        for item in v['items']: growth['item_'+item]=growth.get('item_'+item,0)+1
        for mark in v['marks'].values():growth['mark_'+mark]=growth.get('mark_'+mark,0)+1
    return [base,player,enemy,pair,growth]

def design(games,data):
    _,nodes,_,ends=read_fights(games)
    bosses=[n for n in nodes if n['kind']=='首领']
    # Refit the old model with its original features, targets and folds.
    old=predict(bosses)
    rows=[]
    for r in games:
        prev=None
        for b in initial(r):
            x=before(r,b)
            z=data[x['key']]
            n=nodes[len(rows)]
            require((n['seed'],n['a'],n['d'])==(r['seed'],b['act'],b['row']),'misaligned labels')
            blocks=make_blocks(x,z['ally'],z['foe'],prev)
            # Pilot controls and enemy counterfactuals never become training labels.
            w=sum(z['trials'])
            blocks.append(trial_block(z['trials']))
            n.update(key=x['key'],blocks=blocks,rawTrial=w/len(z['trials']),trialWins=w,trialN=len(z['trials']),
                     resources=resources(x),roster=x['builds'],layout=x['party'],order_slot=x['order'].get('slot',0))
            if b['type']=='boss':
                n['ref']=[sum(a) for a in z['reference']]
                n['edits']=dict(z['without'])
                if b['act']>1:n['edits']['earlier']=z['earlier']
                n['base4']=z['trials'][:4]
            rows.append(n)
            prev=x
    return rows,old,ends

def encode(rows):
    labels=[sorted(set().union(*(r['blocks'][j] for r in rows))) for j in range(6)]
    X=np.array([[r['blocks'][j].get(k,0) for j,cols in enumerate(labels) for k in cols] for r in rows],dtype=float)
    return X,labels

def fit_ridge(X,y,lam):
    # Binomial log likelihood with quadratic regularization and damped Newton steps.
    w=np.zeros(X.shape[1])
    def loss(v):
        z=X@v
        return np.logaddexp(0,z).sum()-y@z+.5*lam@(v*v)
    for _ in range(80):
        p=sigmoid(X@w)
        step=np.linalg.solve((X.T*(p*(1-p)))@X+np.diag(lam),X.T@(y-p)-lam*w)
        if np.max(np.abs(step))<1e-7:return w
        t=1.
        v=loss(w)
        while t>1e-7 and loss(w+t*step)>v+1e-9:t*=.5
        w+=t*step
    raise ValueError('nonconvergence')

def fit_one(X,labels,y,train,end):
    stop=sum(map(len,labels[:end]))
    xx=X[:,:stop]
    mu=xx[train].mean(axis=0)
    sd=xx[train].std(axis=0)
    # Avoid huge single-observation effects for rare indicators.
    denom=np.maximum(sd,np.where(np.max(np.abs(xx[train]),axis=0)<=1,.35,1.e-5))
    good=sd>1.e-9
    std=np.clip((xx-mu)/denom,-5,5)*good
    features=np.column_stack([np.ones(len(xx)),std])
    penalties=[.001]+[pen for pen,cols in zip([1.5,30,22,30,36,.5],labels[:end]) for _ in cols]
    w=fit_ridge(features[train],y[train],np.array(penalties))
    return sigmoid(features@w),dict(intercept=w[0],weights=w[1:].tolist(),mean=mu.tolist(),scale=denom.tolist(),keep=good.tolist())

def estimate(rows):
    X,labels=encode(rows)
    # Archived extra trials are training labels only, with one weight per encounter.
    # On held-out games the evaluation target is always the recorded first attempt.
    y=np.array([r.get('rate',r['win']) for r in rows])
    folds=np.array([r['seed']%5 for r in rows])
    probabilities=np.full((len(rows),6),np.nan)
    for fold in range(5):
        held=folds==fold
        for end in range(1,7):
            pred,_=fit_one(X,labels,y,~held,end)
            probabilities[held,end-1]=pred[held]
    require(np.isfinite(probabilities).all(),'missing held-out predictions')
    for r,ps in zip(rows,probabilities):r['p']=ps.tolist()
    bundle={'version':1}
    for key,end in [('configuration',5),('combined',6)]:
        _,model=fit_one(X,labels,y,np.ones(len(X),dtype=bool),end)
        model.update(labels=labels[:end],clip=5)
        bundle[key]=model
    return bundle

def groups(rows,key):
    out=defaultdict(list)
    for r in rows:out[r[key]].append(r)
    return out

def interval(vals):
    if len(vals)<2 or min(vals)==max(vals):return None
    rng=np.random.default_rng(101)
    return np.quantile(rng.choice(vals,(2000,len(vals))).mean(axis=1),[.025,.975]).tolist()

def compare(rows,f,g):
    # One draw for the whole campaign, not one draw for each retry/replay.
    stats=[(sum((f(r)-r['win'])**2-(g(r)-r['win'])**2 for r in rr),len(rr)) for rr in groups(rows,'seed').values()]
    if len(stats)<2:return None
    idx=np.random.default_rng(240).integers(len(stats),size=(2000,len(stats)))
    numer,denom=np.array(stats).T
    return np.quantile(numer[idx].sum(axis=1)/denom[idx].sum(axis=1),[.025,.975]).tolist()

def trial_block(trials):
    w=sum(trials)
    return {'trial_log_odds_'+str(len(trials)):np.log((w+.5)/(len(trials)-w+.5))}

def forecast(parameters,state,ally,foe,previous=None,trials=None):
    """One previously unseen pre-fight state. No recorded outcome or battle seed required."""
    blocks=make_blocks(state,ally,foe,previous)
    if trials is not None:
        check_trials(trials,16 if state['type']=='boss' else 3)
        blocks.append(trial_block(trials))
        return apply_model(parameters['combined'],blocks)
    return apply_model(parameters['configuration'],blocks)

def apply_model(model,blocks):
    features=np.array([blocks[j].get(k,0) for j,cols in enumerate(model['labels']) for k in cols])
    std=np.clip((features-model['mean'])/model['scale'],-model['clip'],model['clip'])*model['keep']
    return float(sigmoid(model['intercept']+std@model['weights']))

def performance(rows,f):
    p=np.array([f(r) for r in rows])
    win=np.array([r['win']==1 for r in rows])
    called=p<.5
    # Equal risks count as half a correct ordering.
    losses=np.sort(p[~win])
    auc=float((np.searchsorted(losses,p[win],'left')+np.searchsorted(losses,p[win],'right')).mean()/(2*len(losses))) if win.any() and len(losses) else None
    # Flag the riskiest tenth. Fractional credit at tied cutoffs avoids arbitrary row order.
    top=(len(rows)+9)//10
    cut=np.sort(p)[top-1]
    hit=float(((p<cut)&~win).sum()+((p==cut)&~win).sum()*(top-int((p<cut).sum()))/(p==cut).sum())
    return dict(n=len(rows),top=top,hit=hit,lost=len(losses),pred=float(p.mean()),actual=float(win.mean()),
                error=float(np.mean((p-win)**2)),auc=auc,miss=int((~called&~win).sum()),alarm=int((called&win).sum()),
                found=int((called&~win).sum()),wrong=int((called==win).sum()))

def validation(rows):
    out=[]
    for label,sub in [('全部首战',rows),('普通战',[r for r in rows if r['kind']=='普通']),('精英战',[r for r in rows if r['kind']=='精英']),
                       ('全部首领',[r for r in rows if r['kind']=='首领'])]+[('第'+'一二三'[i-1]+'幕首领',[r for r in rows if r['kind']=='首领' and r['a']==i]) for i in (1,2,3)]:
        if not sub:continue
        boss=all('pred' in r for r in sub)
        models={'全部预测胜利':lambda r:1.}
        if boss:models.update({'旧版只看幕和得分':lambda r:r['pred'][1],'旧版完整预测':lambda r:r['pred'][3]})
        for j,method in enumerate(ORDER):models[method]=lambda r,i=j:r['p'][i]
        models['只看独立试打胜率']=lambda r:r['rawTrial']
        scores={k:performance(sub,f) for k,f in models.items()}
        if boss:
            for title,fn in models.items():
                scores[title]['extra']=mean((fn(r)-w)**2 for r in sub for w in r['rolls'][1:])
        baseline='旧版完整预测' if boss else ORDER[0]
        cis={k:compare(sub,models[k],models[baseline]) for k in ORDER[-2:]}
        bins=[]
        for a,b in [(0,.25),(.25,.50),(.50,.75),(.75,.90),(.90,.98),(.98,1.000001)]:
            ss=[r for r in sub if a<=r['p'][-1]<b]
            if ss:bins.append(dict(label=f'{a:.0%}–{b:.0%}',n=len(ss),win=sum(r['win'] for r in ss),pred=mean(r['p'][-1] for r in ss)))
        extra=compare(sub,models[ORDER[-1]],models['只看独立试打胜率'])
        out.append(dict(label=label,stats=scores,base=baseline,ci=cis,bins=bins,vsRaw=extra))
    return out

def ablation(bosses):
    data=[]
    for mode,label in OMIT.items():
        sub=[r for r in bosses if mode in r['edits']]
        if not sub:continue
        diff=[(sum(r['base4'])-sum(r['edits'][mode]))/4 for r in sub]
        pairs=[(a,b) for r in sub for a,b in zip(r['base4'],r['edits'][mode])]
        data.append(dict(label=label,n=len(sub),original=sum(a for a,b in pairs),modified=sum(b for a,b in pairs),
                         gain=sum(a>b for a,b in pairs),harm=sum(a<b for a,b in pairs),delta=mean(diff),ci=interval(diff)))
    return data

def summary(g):
    return dict(n=len(g),wins=sum(r['win'] for r in g),pred=mean(r['p'][-1] for r in g),
                p={k:median(r['blocks'][1][k] for r in g) for k in STATS},
                e={k:median(r['blocks'][2][k] for r in g) for k in STATS},
                growth={k:mean(r['resources'][k] for r in g) for k in GROW},
                scores=[mean(r['p'][j] for r in g) for j in range(6)])
def enemy_summary(g):
    return dict(**summary(g),reference=[sum(r['ref'][j] for r in g) for j in range(3)],
                orders=[dict(name=o,n=len(v),hp=median(r['blocks'][2]['hp'] for r in v),win=sum(r['win'] for r in v),reference=sum(sum(r['ref']) for r in v)) for o,v in sorted(groups(g,'order').items())])

def paired(rows,k):
    sub=[r for r in rows if r[k] is not None]
    return [len(sub),sum(r['win']>r[k] for r in sub),sum(r['win']<r[k] for r in sub)]

def study(rows,ends):
    acts=[]
    for i,g in sorted(groups(rows,'a').items()):
        boss=[r for r in g if r['kind']=='首领']
        if not boss:continue
        trend=[]
        for lo,hi in [(1,5),(6,10),(11,15),(16,16)]:
            # Each opening contributes at most once per segment.
            window=list({r['seed']:r for r in g if lo<=r['d']<=hi}.values())
            if window:trend.append(dict(label=f'{lo}–{hi} 站' if lo!=16 else '首领',**summary(window)))
        acts.append(dict(act=i,n=len(g),first=sum(r['win'] for r in g),boss=summary(boss),trend=trend,changes=ablation(boss),
            reference=[dict(seed=r['seed'],crew=r['build'],relics=r['relics'],pattern=r['pattern']) for r in boss[:3]],
            enemy={k:enemy_summary(v) for k,v in sorted(groups(boss,'name').items())},
            road=[dict(name=k,**summary(v)) for k,v in sorted(groups([r for r in g if r['kind']!='首领'],'name').items(),key=lambda t:-sum(1-u['win'] for u in t[1]))],
            pos=paired(g,'pos'),swap=paired(g,'swap')))
    cases=[]
    for r in rows:
        if 'ref' not in r:continue
        cases.append(dict(key=r['key'],a=r['a'],name=r['name'],pattern=r['pattern'],order=r['order'],buffs=r['buffs'],crew=r['build'],relics=r['relics'],
                          old=r['pred'][3],points=r['score'],p=r['p'],w=r['trialWins'],results=r['results'],ref=r['ref'],base=sum(r['base4']),
                          edits={OMIT[k]:sum(a) for k,a in r['edits'].items()},sp=r['resources'],ally={k:r['blocks'][1][k] for k in STATS},
                          foe={k:r['blocks'][2][k] for k in STATS},leader=r['order_slot'],position=r['pos'],swap=r['swap']))
    return dict(n=len(ends),total=len(rows),wins=sum(r['win'] for r in rows),bosses=len(cases),labels=ORDER,
                passed=sum(r['left']>0 for r in ends),acts=acts,cases=cases,validation=validation(rows))

def export(out,rows,report,model):
    out.mkdir(parents=True,exist_ok=True)
    template=Path(__file__).with_name('four_view.html').read_text(encoding='utf8')
    text=json.dumps(report,ensure_ascii=False,allow_nan=False,separators=(',',':')).replace('</','<\\/')
    (out/'四部分数值模型.html').write_text(template.replace('/*DATA*/',text),encoding='utf8')
    (out/'模型参数.json').write_text(json.dumps(model,ensure_ascii=False,allow_nan=False,indent=1),encoding='utf8')
    with (out/'首战预测.csv').open('w',newline='',encoding='utf-8-sig') as f:
        w=csv.writer(f)
        fields='总生命 较高攻击合计 速度合计 控制人数 续航保护人数 初始气势达百人数 魔攻占比 物防合计 魔防合计 大招倍率乘攻击合计 解控与保护人数 治疗人数'.split()
        w.writerow(['开局','验证组','幕','站','类型','敌人','号令','增益','阵型','站位与队伍','遗物','首战获胜','重打次数','最终通过',
                    '旧得分','旧完整模型胜率',*ORDER,'独立试打场次','独立试打胜场','出战人数','晋升累计阶数','装备数','锻印数','遗物数',
                    *[side+k for side in ('我方','敌方') for k in fields],'只还原站位后胜负','只还原人员后胜负'])
        for r in rows:
            w.writerow([r['seed'],r['seed']%5+1,r['a'],r['d'],r['kind'],r['name'],r['order'],'、'.join(r['buffs']),r['pattern'],r['build'],r['relics'],
                        r['win'],r['attempts']-1,r['passed'],r.get('score',''),r['pred'][3] if 'pred' in r else '',*r['p'],r['trialN'],r['trialWins'],
                        *[r['resources'][k] for k in GROW],*[r['blocks'][j][k] for j in (1,2) for k in STATS],r['pos'],r['swap']])
    with (out/'首领同场对照.csv').open('w',newline='',encoding='utf-8-sig') as f:
        w=csv.writer(f)
        w.writerow(['开局','幕','首领','号令','增益','参照队一胜场共两场','参照队二胜场共两场','参照队三胜场共两场',
                    *[t+str(i) for t in ['完整配置','无装备','无遗物','全员C','无锻印','上一幕配置'] for i in range(1,5)]])
        for r in rows:
            if 'ref' not in r:continue
            w.writerow([r['seed'],r['a'],r['name'],r['order'],'、'.join(r['buffs']),*r['ref'],*r['base4'],
                        *[v for k in ['gear','relics','grades','marks','earlier'] for v in r['edits'].get(k,['']*4)]])
    with (out/'验证结果.csv').open('w',newline='',encoding='utf-8-sig') as f:
        w=csv.writer(f)
        w.writerow(['范围','方法','首战数','首战失利','平均预测胜率','真实首战胜率','平均平方误差','风险排序正确率','预警命中','漏报','误报','判错合计','优先检查场数','前一成预计覆盖失利','原档另外七场平均平方误差'])
        for s in report['validation']:
            for title,v in s['stats'].items():w.writerow([s['label'],title,*[v[k] for k in ('n','lost','pred','actual','error','auc','found','miss','alarm','wrong','top','hit')],v.get('extra','')])
    print('开局、首战、首领',report['n'],report['total'],report['bosses'])
    for s in report['validation']:
        print(s['label'],[(round(t['error'],5),t['wrong']) for t in s['stats'].values()])

def main():
    p=argparse.ArgumentParser()
    p.add_argument('--input',type=Path,required=True)
    p.add_argument('--cache',type=Path,default=CACHE)
    p.add_argument('--output',type=Path,default=ROOT/'.godot'/'four-results')
    opt=p.parse_args()
    games,stats=read_cache(opt.input,opt.cache)
    rows,old,ends=design(games,stats)
    require(len(rows)==6487 and len(ends)==240 and sum(r['kind']=='首领' for r in rows)==650,'wrong cohort')
    model=estimate(rows)
    report=study(rows,ends)
    export(opt.output,rows,report,model)

if __name__=='__main__':main()


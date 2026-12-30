"""Analyze a single, fresh set of three-heart selective campaigns. No project state writes."""
import argparse
import csv
import json
import re
from pathlib import Path
from collections import Counter, defaultdict
from statistics import mean, NormalDist
from strength_model import BASE, ORDERS, BUFFS, KINDS, fit, sigmoid, require, np

TITLE = ['第一幕','第二幕','第三幕']
ITEMS = {e['id']: e['name'] for e in json.loads((BASE/'data/equipment/catalog.json').read_text(encoding='utf8'))['items']}
RELICS = dict(re.findall(r'&"(\w+)": \["([^"]+)"', (BASE/'scripts/relics/relic_catalog.gd').read_text(encoding='utf8')))
CHANGES = {'hp90':'敌方生命减少 10%', 'hp110':'敌方生命增加 10%', **BUFFS}

def read_runs(folder, prefix, start, count):
    runs, bank = {}, None
    for path in sorted(folder.glob(prefix+'-*.jsonl')):
        if not path.stem[len(prefix)+1:].isdigit(): continue
        errors = path.with_suffix('.err').read_text(encoding='utf8')
        require(not errors.strip(), f'engine error in {path}: {errors[:180]}')
        rows = path.read_text(encoding='utf8').splitlines()
        ref = json.loads(rows[0])['bank']
        if bank is None: bank = ref
        require(len(ref)==6 and ref==bank and len(rows)>1, 'invalid batch')
        log = path.with_suffix('.out').read_text(encoding='utf8')
        for line in rows[1:]:
            r = json.loads(line)
            s = r['seed']
            require(r['policy']=='selective' and r['max_hearts']==3 and s not in runs, 'mixed or repeated starts')
            require(f'SAMPLE {s} elapsed_ms=' in log, 'incomplete batch')
            runs[s] = r
    require(set(runs)==set(range(start,start+count)), 'missing or unexpected seeds')
    return [runs[k] for k in sorted(runs)], bank

def battle_name(b):
    return TITLE[b['act']-1]+f"第{b['row']}站"

def party_text(b, full=False):
    labels = []
    for slot,key in sorted(b['party'].items()):
        k = str(key)
        build = b['builds'][k]
        label = f"{slot}格 {build['name']} "+'CBAS'[b['grades'][k]]+'级'
        if full:
            details = ['晋升路线'+build['route']] if build['route'] else []
            details.extend(ITEMS[i] for i in build['items'])
            details.extend({'basic':'普攻','ultimate':'大招'}[u]+v for u,v in build['marks'].items())
            if details: label += '（'+'、'.join(details)+'）'
        labels.append(label)
    return '，'.join(labels)

def read_fights(runs):
    battles, nodes, samples, endings = [], [], [], []
    for run in runs:
        seed = run['seed']
        prev = None
        hearts = 3
        cleared = 0
        seen = set()
        for b in run['fights']:
            a,depth,t = b['act'],b['row'],b['type']
            retry = b['attempt']>1
            require(hearts>0 and b['hearts_before']==hearts and b['outcome'] in ['victory','defeat','draw'], 'wrong hearts or outcome')
            require(1<=depth<=16 and 1<=a==cleared+1<=3 and (t=='boss')==(depth==16), 'invalid act or depth')
            require(len(set(b['buffs']))==len(b['buffs'])=={'monster':0,'elite':1,'boss':3}[t], 'wrong enemy buffs')
            require(set(b['builds'])==set(b['grades'])==set(map(str,b['party'].values())) and len(b['party'])==len(b['grades']), 'invalid party')
            require(len(b['relic_ids'])==b['relic_count'], 'missing relic')
            if prev and prev['outcome']!='victory':
                require(b['attempt']==prev['attempt']+1 and all(prev[k]==b[k] for k in ['act','row','enemy','type','order','buffs']), 'retry switched encounter')
                require(b['roll'] not in nodes[-1]['attempt_rolls'], 'retry reused roll')
            else:
                require(b['attempt']==1 and (not prev or (a,depth)>(prev['act'],prev['row'])), 'invalid visit sequence')
            win = int(b['outcome']=='victory')
            hearts -= 1-win
            cleared += int(t=='boss' and win)
            crew = b['builds']
            medium = crew[str(b['medium']['index'])]['name'] if 'index' in b.get('medium',{}) else '无'
            positions = b.get('without_position')
            swap = b.get('without_rotation')
            for x in (positions,swap): require(x in [None,'victory','defeat','draw'], 'bad comparison')
            v = dict(seed=seed,a=a,d=depth,kind=KINDS[t],name=b['label'],order=ORDERS[b['strength_order']],
                     buffs=[BUFFS[i] for i in b['buffs']],hearts=b['hearts_before'],after=hearts,attempt=b['attempt'],
                     win=win,draw=int(b['outcome']=='draw'),steps=b['actions'],rounds=b['rounds'],overtime=int(b['overtime']),
                     medium=medium,gold=b['gold'],pattern=b['pattern'],units=party_text(b),build=party_text(b,True),
                     relics='、'.join(RELICS[k] for k in b['relic_ids']),names=[u['name'] for u in crew.values()],
                     gear=sum(len(u['items']) for u in crew.values()),marks=sum(len(u['marks']) for u in crew.values()),
                     top=sum(k>=2 for k in b['grades'].values()),firstkill=b['opening']['first_ko'],ult=b['opening']['full'],
                     pos=None if positions is None else int(positions=='victory'),
                     swap=None if swap is None else int(swap=='victory'),changed=int(retry and any(b[k]!=prev[k] for k in ('pattern','party','grades','builds','relic_ids'))))
            battles.append(v)
            if not retry:
                nodes.append(dict(v,passed=win,attempts=1,spent=1-win,attempt_rolls=[b['roll']],results=[win]))
            else:
                n=nodes[-1]
                n['attempts']+=1
                n['spent']+=1-win
                n['passed']=win
                n['attempt_rolls'].append(b['roll'])
                n['results'].append(win)
            stage='第一幕首站' if (a,depth)==(1,1) else TITLE[a-1]+KINDS[t]
            probe = stage not in seen and (stage=='第一幕首站' or t!='monster' or depth>=6)
            require(probe==('sample' in b), 'missing or repeated test')
            prev = b
            if not probe: continue
            seen.add(stage)
            p=b['sample']
            raw=p['margins']
            rolls=[win]+p['reroll']
            check=p['control']
            require(check['won']==win and check['actions']==b['actions'] and check['draw']==bool(v['draw']), 'original replay mismatch')
            require(len(raw)==12 and all(-1.00001<=x<=1.00001 for x in raw), 'benchmark invalid')
            require(len(rolls)==(8 if t=='boss' else 4) and set(rolls)<={0,1}, 'roll count')
            require(v['medium']==p['medium'].replace('无通灵师','无') and p['seals']==v['marks'] and p['gear']==v['gear'], 'snapshot mismatch')
            if t=='boss':
                require(len(p['rolls'])==len(set(p['rolls']))==8 and p['rolls'][0]==b['roll'], 'duplicate boss replay')
                require(set(p['changes'])==set(b['buffs'])|{'hp90','hp110'},'incomplete paired conditions')
                require(all(len(x)==3 and set(x)<={0,1} for x in p['changes'].values()), 'missing paired replays')
                require([p['changes'][k][0] for k in ['hp90','hp110']]==p['health'], 'health mismatch')
            score=50+50*mean(raw)
            n=nodes[-1]
            n.update(stage=stage,score=score,raw=raw,rolls=rolls,rate=mean(rolls),changes=p.get('changes',{}),hp=p['health'])
            v.update(stage=stage,score=score)
            samples.append(n)
        require('第一幕首站' in seen and hearts==run['hearts_left'] and cleared==run['cleared'] and (hearts>0)==(cleared==3), 'unfinished run')
        endings.append(dict(seed=seed,cleared=cleared,left=hearts,stop='三幕通关' if hearts else battle_name(prev)+' '+prev['label'],battles=len(run['fights'])))
    return battles,nodes,samples,endings

def wilson(k,n):
    if not n: return [None,None]
    z=1.959964
    p=k/n
    half=z*(p*(1-p)/n+z*z/(4*n*n))**.5
    return [max(0,(p+z*z/(2*n)-half)/(1+z*z/n)),min(1,(p+z*z/(2*n)+half)/(1+z*z/n))]

def interval(values):
    # One value per independent start in this subset. Never treat the replays as new starts.
    if len(values)<2 or min(values)==max(values):return None
    rng=np.random.default_rng(718)
    return np.quantile(rng.choice(values,(2000,len(values))).mean(axis=1),[.025,.975]).tolist()

def grouped(rows,field):
    out=defaultdict(list)
    for r in rows:out[r[field]].append(r)
    return out

def counts(rows):
    w=sum(r['win'] for r in rows)
    p=sum(r['passed'] for r in rows)
    return dict(n=len(rows),first=w,saved=p-w,passed=p,lost=len(rows)-p,spent=sum(r['spent'] for r in rows),
                tries=sum(r['attempts'] for r in rows),roots=len({r['seed'] for r in rows}),
                overtime=sum(r['overtime'] for r in rows),steps=float(np.median([r['steps'] for r in rows])) if rows else None)

def paired(rows,field):
    g=[r for r in rows if r[field]!=None]
    return [len(g),sum(r['win']>r[field] for r in g),sum(r['win']<r[field] for r in g)]

def detail(rows):
    stats=counts(rows)
    stats.update(pos=paired(rows,'pos'),swap=paired(rows,'swap'))
    return stats

def distribution(rows):
    if not rows: return None
    require(len(rows)==len({r['seed'] for r in rows}),'duplicate distribution')
    values=np.array([r['score'] for r in rows])
    sd=float(values.std())
    avg=float(values.mean())
    pct=np.quantile(values,[.1,.25,.5,.75,.9]).tolist()
    norm=NormalDist(avg,sd) if sd>0 else None
    gap=max((max(abs(i/len(rows)-norm.cdf(x)),abs((i+1)/len(rows)-norm.cdf(x))) for i,x in enumerate(sorted(values))),default=0) if norm else None
    tests=[r['rate'] for r in rows]
    groups=[]
    for ids in np.array_split(np.argsort(values),min(4,len(rows))):
        g=[rows[j] for j in ids]
        groups.append(dict(low=min(r['score'] for r in g),high=max(r['score'] for r in g),**counts(g),rate=mean(r['rate'] for r in g)))
    return dict(**detail(rows),avg=avg,sd=sd,q=pct,gap=gap,rate=mean(tests),ci=interval(tests),bands=groups,
                mixed=sum(0<x<1 for x in tests),none=sum(x==0 for x in tests),always=sum(x==1 for x in tests),
                points=[[round(r['score'],5),r['win'],r['passed'],r['rate'],r['seed']] for r in rows],
                benchmark=[mean(50+25*(r['raw'][j]+r['raw'][j+1]) for r in rows) for j in range(0,12,2)],
                repeat=float(np.median([abs(mean(r['raw'][::2])-mean(r['raw'][1::2]))*50 for r in rows])),
                hp=[sum(r['hp'][j] for r in rows) for j in range(2)])

def effects(rows):
    out=[]
    for key,title in CHANGES.items():
        g=[r for r in rows if key in r['changes']]
        if not g:continue
        pairs=[(x,y) for r in g for x,y in zip(r['rolls'][:3],r['changes'][key])]
        diff=[mean(r['changes'][key])-mean(r['rolls'][:3]) for r in g]
        out.append(dict(name=title,n=len(g),base=sum(x for x,y in pairs),alt=sum(y for x,y in pairs),
                        gain=sum(y>x for x,y in pairs),harm=sum(y<x for x,y in pairs),delta=mean(diff),ci=interval(diff)))
    return out

def predict(bosses):
    # Held-out games never contribute to training, including the other chapters of the same game.
    def indicators(groups):
        cols=sorted({k for x in groups for k in x})
        return np.array([[int(k in g) for k in cols] for g in groups],dtype=float)
    folds=np.array([r['seed']%5 for r in bosses])
    y=np.array([r['rate'] for r in bosses])
    original=np.array([r['win'] for r in bosses])
    chapter=indicators([[r['a']] for r in bosses])
    score=np.array([[(r['score']-50)/10] for r in bosses])
    matchup=indicators([[r['name'],r['order'],*r['buffs'],r['medium']] for r in bosses])
    specific=np.array([[(r['raw'][j]+r['raw'][j+1])/2 for j in range(0,12,2)] for r in bosses])
    lineup=indicators([r['names'] for r in bosses])
    pieces=np.array([[r['top']/5,r['gear']/5,r['marks']/5] for r in bosses])
    output=[]
    for label,features in [('只看第几幕',[chapter]),('再看队伍得分',[chapter,score]),
                            ('再看首领、号令、增益和通灵师',[chapter,score,matchup]),
                            ('再看队员、装备数、锻印数、品级和六组单项得分',[chapter,score,matchup,lineup,pieces,specific])]:
        x=np.hstack(features)
        penalty=np.full(x.shape[1],2.)
        penalty[:chapter.shape[1]]=.05
        if len(features)>1:penalty[chapter.shape[1]]=.2
        pred=np.zeros(len(y))
        for fold in range(5):
            test=folds==fold
            pred[test]=sigmoid(x[test]@fit(x[~test],y[~test],penalty))
        error=(pred-original)**2
        for r,v in zip(bosses,pred):r.setdefault('pred',[]).append(float(v))
        by_start=grouped(bosses,'seed')
        for r,v in zip(bosses,error):r.setdefault('err',[]).append(float(v))
        output.append(dict(label=label,error=float(error.mean()),repeat=float((y*(1-pred)**2+(1-y)*pred**2).mean()),
                           byAct=[float(error[chapter[:,i]==1].mean()) for i in range(chapter.shape[1])]))
    # Compare each richer model against the score-only model on the same held-out starts.
    sizes=np.array([len(v) for v in by_start.values()])
    rng=np.random.default_rng(50)
    indexes=rng.integers(0,len(sizes),(2000,len(sizes)))
    for j,item in enumerate(output):
        delta=np.array([sum(r['err'][j]-r['err'][1] for r in g) for g in by_start.values()])
        item['ci']=np.quantile(delta[indexes].sum(axis=1)/sizes[indexes].sum(axis=1),[.025,.975]).tolist()
    return output

def boss_view(rows):
    return dict(**distribution(rows),firstCI=wilson(sum(r['win'] for r in rows),len(rows)),
                clearCI=wilson(sum(r['passed'] for r in rows),len(rows)),effects=effects(rows),
                byOrder=[dict(order=k,**detail(v)) for k,v in sorted(grouped(rows,'order').items())],
                byHeart=[dict(heart=h,**counts([r for r in rows if r['hearts']==h])) for h in (3,2,1)])

def build(runs,bank):
    battles,nodes,samples,ends=read_fights(runs)
    bosses=[v for v in nodes if v['kind']=='首领']
    tests=predict(bosses)
    acts=[]
    for a in (1,2,3):
        g=[r for r in nodes if r['a']==a]
        arrive=sum(s['cleared']>=a-1 for s in ends)
        boss=[r for r in g if r['kind']=='首领']
        wins=sum(s['cleared']>=a for s in ends)
        require(arrive-wins==sum(1-r['passed'] for r in g) and wins==sum(r['passed'] for r in boss),'stage totals')
        parts=[dict(kind=k,**detail([r for r in g if r['kind']==k])) for k in KINDS.values()]
        # Each segment groups its actual battles by start, including bypassed segments in the denominator.
        segments=[]
        for first,last in ((1,5),(6,10),(11,15),(16,16)):
            before={r['seed'] for r in g if r['d']<first and not r['passed']}
            sub=[r for r in g if first<=r['d']<=last]
            per_seed=grouped(sub,'seed')
            touch=sum(any(v['spent'] for v in ss) for ss in per_seed.values())
            entry=arrive-len(before)
            segments.append(dict(label=f'第 {first}–{last} 站' if first!=last else '首领',entry=entry,touch=touch,
                                 **counts(sub)))
        station=[dict(d=d,**detail([r for r in g if r['d']==d])) for d in range(1,17)]
        enemies=[dict(name=k,kind=v[0]['kind'],**detail(v)) for k,v in grouped(g,'name').items()]
        orders=[dict(name=k,**detail(v)) for k,v in grouped([r for r in g if r['kind']!='首领'],'order').items()]
        acts.append(dict(a=a,segments=segments,enter=arrive,reached=len(boss),won=wins,ci=wilson(wins,arrive),parts=parts,stations=station,
                         enemies=sorted(enemies,key=lambda x:(-x['lost'],-x['spent'],x['name'])),orders=orders,
                         **detail(g)))
    bossdata={}
    for act,group in sorted(grouped(bosses,'a').items()):
        bossdata[TITLE[act-1]+'首领']=boss_view(group)
        for name,g in sorted(grouped(group,'name').items()):
            bossdata[name]=boss_view(g)
    # No player choice depends on any of these replays.
    stages={stage:distribution(g) for stage,g in grouped(samples,'stage').items() if g[0]['kind']!='首领'}
    fin=Counter(r['left'] for r in ends)
    require(sum(r['spent'] for r in nodes)==sum(3-s['left'] for s in ends)==sum(1-r['win'] for r in battles),'heart reconciliation')
    probe_count=sum(18+(17 if r['kind']=='首领' else 0) for r in samples)
    records=[]
    for r in bosses:
        records.append(dict(seed=r['seed'],a=r['a'],name=r['name'],hearts=r['hearts'],order=r['order'],buffs=r['buffs'],crew=r['build'],
                            pattern=r['pattern'],relics=r['relics'],steps=r['steps'],score=round(r['score'],3),results=r['results'],
                            rolls=sum(r['rolls']),pos=r['pos'],swap=r['swap'],pred=r['pred']))
    stops = Counter(sum(x['spent']>0 for x in rows) for rows in grouped(nodes,'seed').values() if not rows[-1]['passed'])
    result=dict(n=len(runs),lossPattern=[stops[j] for j in (1,2,3)],start=min(r['seed'] for r in runs),last=max(r['seed'] for r in runs),battles=len(battles),rooms=len(nodes),
                tests=tests,acts=acts,boss=bossdata,other=stages,probeCount=probe_count,states=len(samples),
                controls=sum((r['pos'] is not None)+(r['swap'] is not None) for r in nodes),
                hearts=[fin[i] for i in range(4)],wins=len(runs)-fin[0],ci=wilson(len(runs)-fin[0],len(runs)),
                draws=sum(r['draw'] for r in battles),retryChanges=sum(r['changed'] for r in battles),overall=detail(nodes),
                bossCount=len(bosses),cases=records,bank=[r['name'] for r in bank],
                anySwap=len({r['seed'] for r in nodes if r['swap']!=None}),anyPos=len({r['seed'] for r in nodes if r['pos']!=None}),
                retries=[dict(attempt=j,n=len(g),won=sum(v['win'] for v in g)) for j,g in sorted(grouped(battles,'attempt').items())],
                medium=[dict(name=m,**counts(g)) for m,g in sorted(grouped([r for r in bosses if r['a']==3],'medium').items())])
    return result,battles,nodes,samples,ends

def write_table(folder,name,header,rows):
    columns=header.split()
    with (folder/(name+'.csv')).open('w',encoding='utf-8-sig',newline='') as f:
        w=csv.writer(f)
        w.writerow(columns)
        for row in rows:
            require(len(row)==len(columns), 'column mismatch in '+name)
            w.writerow(row)

def outcome(x):
    return '' if x is None else ('胜' if x else '未胜')

def add_reviews(folder,prefix,result,battles):
    final={r['seed']:r for r in battles if r['after']==0}
    seen=set()
    rows=[]
    def valid(v):
        return len(v)==5 and all(x in (0,1) for x in v)
    for path in sorted(folder.glob(prefix+'-*.review')):
        if not path.stem[len(prefix)+1:].isdigit(): continue
        batch=json.loads(path.read_text(encoding='utf8'))
        seeds=batch['seeds']
        require(len(set(seeds))==len(seeds) and not seen.intersection(seeds),'duplicate review')
        seen.update(seeds)
        require(sorted(set(seeds).intersection(final))==sorted(r['seed'] for r in batch['losses']),'missing loss review')
        for x in batch['losses']:
            b=final[x['seed']]
            require(valid(x['base']) and x['position']['tries']==x['slots']*(x['slots']-1)//2,'invalid position controls')
            row={k:b[k] for k in ('seed','a','d','name','order','attempt','buffs','build')}
            row.update(base=x['base'])
            for mode in ('position','reserve'):
                p=x[mode]
                require(0<=p['wins']<=p['tries'] and bool(p['first'])==(p['wins']>0),'invalid move count')
                if p['first']: require(valid(p['first']['fresh']) and p['first']['action'],'invalid extra trials')
                row[mode]=dict(tries=p['tries'],wins=p['wins'],**p['first'])
            rows.append(row)
    require(seen==set(range(result['start'],result['last']+1)) and len(rows)==len(final),'review coverage')
    review=dict(rows=sorted(rows,key=lambda x:x['seed']),both=sum(bool(x['position']['wins'] and x['reserve']['wins']) for x in rows),
                either=sum(bool(x['position']['wins'] or x['reserve']['wins']) for x in rows))
    for k in ('position','reserve'):
        pairs=[(sum(r['base']),sum(r[k]['fresh'])) for r in rows if r[k]['wins']]
        review[k]=dict(eligible=sum(r[k]['tries']>0 for r in rows),tried=sum(r[k]['tries'] for r in rows),won=len(pairs),
                       better=sum(y>x for x,y in pairs),same=sum(y==x for x,y in pairs),worse=sum(y<x for x,y in pairs),
                       strong=sum(y>x and y>=4 for x,y in pairs),base=sum(x for x,y in pairs),alt=sum(y for x,y in pairs),
                       ci=interval([(y-x)/5 for x,y in pairs]))
    result['review']=review

def review_row(r):
    out=[r['seed'],r['a'],r['d'],r['name'],r['order'],'、'.join(r['buffs']),r['attempt'],r['build'],sum(r['base']),*r['base']]
    for k in ('position','reserve'):
        p=r[k]
        out.extend([p['tries'],p['wins'],p.get('action',''),sum(p['fresh']) if p['wins'] else '',*p.get('fresh',['']*5)])
    return out

def export(folder,result,battles,nodes,samples,ends):
    folder.mkdir(exist_ok=True,parents=True)
    write_table(folder,'每局结果','开局编号 布阵策略 通过幕数 剩余爱心 战斗次数 最终结果',
                ([r['seed'],'换人换位',r['cleared'],r['left'],r['battles'],r['stop']] for r in ends))
    write_table(folder,'每次战斗','开局编号 幕 站 本关第几次打 战前爱心 战后爱心 结果 关卡类型 敌人 号令 敌方增益 回合数 出手数 是否超限 首回合我方大招次数 首回合我方击倒次数 通灵师 阵型 站位与队员配置 穿戴件数 锻印数 A或S人数 遗物 金币 本次重打是否更换配置 只还原位置的结果 只换回队员的结果',
                ([r['seed'],r['a'],r['d'],r['attempt'],r['hearts'],r['after'],'平局' if r['draw'] else ('胜' if r['win'] else '败'),r['kind'],r['name'],r['order'],'、'.join(r['buffs']),r['rounds'],r['steps'],r['overtime'],r['ult'],r['firstkill'],r['medium'],r['pattern'],r['build'],r['gear'],r['marks'],r['top'],r['relics'],r['gold'],('是' if r['changed'] else '否') if r['attempt']>1 else '',outcome(r['pos']),outcome(r['swap'])] for r in battles))
    cols=' '.join(name+str(i)+'剩余生命比例之差' for name in result['bank'] for i in (1,2))
    write_table(folder,'队伍强度','开局编号 幕 站 测量时机 敌人 号令 敌方增益 战前爱心 队伍得分 首战结果 本关共打几次 最终是否通过 同一配置试打次数 试打胜场 敌方生命减少一成 敌方生命增加一成 只按幕预测胜率 加得分预测胜率 加对阵预测胜率 加阵容细节预测胜率 '+cols,
                ([r['seed'],r['a'],r['d'],r['stage'],r['name'],r['order'],'、'.join(r['buffs']),r['hearts'],round(r['score'],6),outcome(r['win']),r['attempts'],'是' if r['passed'] else '否',len(r['rolls']),sum(r['rolls']),*[outcome(x) for x in r['hp']],*([round(x,7) for x in r['pred']] if 'pred' in r else ['']*4),*r['raw']] for r in samples))
    write_table(folder,'首领对照','开局编号 幕 首领 号令 敌方原有增益 单独改动 原战 重放二 重放三 改后第一战 改后第二战 改后第三战 从输变赢次数 从赢变输次数',
                ([r['seed'],r['a'],r['name'],r['order'],'、'.join(r['buffs']),('去掉' if k in BUFFS else '')+CHANGES[k],
                  *map(outcome,r['rolls'][:3]),*map(outcome,v),sum(y>x for x,y in zip(r['rolls'],v)),sum(y<x for x,y in zip(r['rolls'],v))]
                 for r in samples for k,v in r['changes'].items()))
    head='开局编号 幕 站 敌人 号令 敌方增益 本关第几次打 原站位与队员配置 原队五场胜数 原1 原2 原3 原4 原5'
    for label in ('换位','换人'):
        head+=' '+' '.join(label+s for s in ('可选数','原战能赢数','首个能赢的动作','五场胜数','1','2','3','4','5'))
    write_table(folder,'出局复盘',head,(review_row(r) for r in result['review']['rows']))
    template=Path(__file__).with_name('party_view.html').read_text(encoding='utf8')
    data=json.dumps(result,ensure_ascii=False,allow_nan=False,separators=(',',':')).replace('</','<\\/')
    (folder/'换人换位实测.html').write_text(template.replace('/*DATA*/',data),encoding='utf8')

if __name__=='__main__':
    parser=argparse.ArgumentParser()
    parser.add_argument('--folder',type=Path,default=BASE/'.godot'/'strength')
    parser.add_argument('--output',type=Path,default=BASE/'.godot'/'party-report')
    parser.add_argument('--prefix',default='party240')
    parser.add_argument('--start',type=int,default=5000)
    parser.add_argument('--count',type=int,default=240)
    opt=parser.parse_args()
    require(opt.prefix.isalnum() and opt.count>=5,'invalid sample arguments')
    bundle=build(*read_runs(opt.folder,opt.prefix,opt.start,opt.count))
    add_reviews(opt.folder,opt.prefix,bundle[0],bundle[1])
    export(opt.output,*bundle)
    data=bundle[0]
    print('Starts, wins, rooms, fights, snapshots, hearts left:',*[data[k] for k in ('n','wins','rooms','battles','states','hearts')])
    for a in data['acts']: print(a['a'],a['enter'],a['reached'],a['won'],a['spent'])


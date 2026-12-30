"""Only the first result at each visited node trains these models. No simulator or reroll labels."""
import csv,json,zipfile,argparse
from pathlib import Path
from collections import Counter,defaultdict
from statistics import mean
import four_model as old
from four_replay import before,initial,load_games
from strength_model import require,np,sigmoid,ORDERS,BUFFS,KINDS
from party_model import party_text,RELICS
ROLES={7:'艾米',8:'雷恩',9:'烛黎',10:'瑟琳'}
SECTIONS=['首领战中的通灵师','通灵师与增益组合','将领同路压力','核心装备、锻印与保护','此前实战']
def played(b):
    # Only genuine earlier first attempts. Never call this until the current features are frozen.
    med=b.get('medium',{})
    return dict(a=b['act'],kind=b['type'],failed=int(b['outcome']!='victory'),
                names=set(b['party'].values()),med=med.get('index'),actions=b['actions'],rounds=b['rounds'],
                kills=b['opening']['first_ko'],full=b['opening']['full'],blocked=med.get('blocked',0),
                transforms=med.get('transform',0),controls=med.get('controls',0),souls=med.get('souls',0),
                turns=med.get('actions',0),leader=med.get('leader_controls',0))

def history(x,trail):
    who=next((i for i in x['party'].values() if i in ROLES),None)
    team=set(x['party'].values())
    previous=[s for s in trail if s['a']==x['act']][-5:]
    same=[s for s in previous if who is not None and s['med']==who]
    h={'available':int(bool(previous)),'same':len(same)/5,'earlier_loss':int(any(s['failed'] for s in trail))}
    if previous:
        h['duration']=mean(min(f['actions'],125)/60 for f in previous)
        h['rounds']=mean(min(f['rounds'],12)/5 for f in previous)
        h['overlap']=mean(len(f['names']&team)/5 for f in previous)
        h['no_kill']=mean(int(not f['kills']) for f in previous)
        h['zero_full']=mean(int(not f['full']) for f in previous)
        h['early_kill']=mean(min(f['kills'],3) for f in previous)
        h['early_full']=mean(min(f['full'],4) for f in previous)
    if same:
        h['per_action']=mean(f['transforms']/max(f['turns'],1) for f in same)
        h['no_transform']=mean(int(not f['transforms']) for f in same)
        h['no_action']=mean(int(not f['turns']) for f in same)
        h['med_controls']=mean(f['controls']/max(f['turns'],1) for f in same)
        h['leader_hits']=mean(int(f['leader']>0) for f in same)
        h['med_souls']=mean(f['souls']/max(f['turns'],1) for f in same)
    return h

def read(source,archive):
    # Project input down to the pre-battle whitelist. Ignore simulated results, test seeds, audit fields and scores.
    games=load_games(source)
    panel={}
    with zipfile.ZipFile(archive) as z:
        for path in z.namelist():
            if not path.endswith('.jsonl'):continue
            for line in z.read(path).splitlines():
                obj=json.loads(line)
                panel[obj['key']]=(obj['ally'],obj['foe'])
    data=[]
    for game in games:
        prev=None
        trail=[]
        for b in initial(game):
            x=before(game,b)
            ally,foe=panel[x['key']]
            require(set(ally)==set(x['party']),'party mismatch')
            info,blocks=describe(x,ally,foe)
            hist=history(x,trail)
            info.update(last=len([h for h in trail if h['a']==x['act']][-5:]),lastActions=round(hist.get('duration',0)*60,1))
            blocks.append(hist)
            base=old.make_blocks(x,ally,foe,prev)
            data.append(dict(key=x['key'],seed=game['seed'],a=x['act'],d=x['row'],boss=x['type']=='boss',kind=KINDS[x['type']],
                             name=b['label'],order=ORDERS[x['order'].get('kind','')],buffs=[BUFFS[k] for k in x['buffs']],
                             build=party_text(x,True),pattern=x['pattern'],relics='、'.join(RELICS[k] for k in x['relic_ids']),
                             info=info,features=blocks,base=base,win=int(b['outcome']=='victory')))
            trail.append(played(b))
            prev=x
    require(len(data)==len(panel)==6487 and len(set(r['key'] for r in data))==6487 and sum(r['win'] for r in data)==6382,'wrong cohort')
    return data

def describe(x,ally,foe):
    order=x['order']
    okind=order.get('kind','')
    flags=set(x['buffs'])
    lead=int(order.get('slot',0))
    lane=lambda pos:(int(pos)-1)%3
    positions=sorted(int(s) for s in ally)
    slot=next((int(p) for p,k in x['party'].items() if k in ROLES),0)
    who=ROLES.get(x['party'].get(str(slot)),'无通灵师')
    core=slot or int(max(ally,key=lambda p:ally[p]['atk']))
    hero=ally[str(core)]
    build=x['builds'][str(x['party'][str(core)])]
    guard=positions[:2] if 'counter_bastion' in x['relic_ids'] else []
    aligned=[p for p in positions if lead and lane(p)==lane(lead)]
    first=min(aligned,default=0)
    same=[p for p in positions if lane(p)==lane(core)]
    exposed=min(same)==core
    corelane=[u for p,u in foe.items() if lane(p)==lane(core)]
    atk=sum(u['atk'] for u in foe.values())
    health=sum(u['hp'] for u in ally.values())
    mag=sum(u['atk']*u['magic'] for u in ally.values())/sum(u['atk'] for u in ally.values())
    effects=lambda p:set(ally[str(p)]['effects'])
    # Algebraic pressure indicators only. They never advance time, apply an action or read an outcome.
    def power(units,target):
        return sum(max(0,u['atk']-target['res' if u['magic'] else 'def']) for u in units)
    amp=(1+.01*order.get('attack',0))*(1.5 if 'damage' in flags else 1)
    cap=.7 if 'bastion' in flags else 1.
    dur=(1+.3*('rebirth' in flags)+.24*('triage' in flags))
    leader=foe.get(str(lead))
    def factor(u):
        return .15 if (u['magic'] and okind=='mirror') or (not u['magic'] and okind=='iron') else 1.
    direct=sum(power([ally[str(p)]],leader)*factor(ally[str(p)]) for p in aligned) if leader else 0
    pressure=power(corelane,ally[str(min(same))])*amp/ally[str(min(same))]['hp']
    channel=direct*cap*(1-(order.get('cover',0)//2)/100)/max(1,leader['hp'] if leader else 1)
    suppress={'iron':'armor_down','mirror':'magic_down','triage':'healing_block','ward':'immunity_pierce','drum':'control_guard'}.get(okind,'')
    counter=any(suppress in effects(i) for i in aligned)
    control=any(effects(i)&{'stun','ultimate_seal'} for i in aligned)
    atk_first=int(sum(u['speed'] for u in foe.values())>sum(u['speed'] for u in ally.values()))
    a=x['act']
    base={'act'+str(a):1,'type'+x['type']:1,'enemy_'+x['enemy']:1,'station':x['row']/16}
    heroes={'medium_'+who:1}
    for member in x['party'].values():
        if member not in ROLES:heroes['ally'+str(member)]=1
    enemy={'order_'+okind:1,**{'buff_'+f:1 for f in flags},'enemy_faster':atk_first}
    lanevars=dict(core_pressure=pressure,against_leader=channel,exposed=int(exposed),matching=int(counter),leader_control=int(control),
                  line_count=len(aligned),front_guard=int(first in guard),lane_blocked=int(core!=first),foe_position=lead,
                  mixed_resist=mag*int(okind=='mirror')+(1-mag)*int(okind=='iron'))
    growth=dict(morale=hero['morale']/100,core_hp=hero['hp']/40000,core_power=hero['atk']/20000,
                core_items=len(build['items']),core_mark=len(build['marks']),core_shelter=int(core in guard),
                advanced=sum(min(2,k) for k in x['grades'].values()),ally_total=health/180000,
                allied_items=sum(len(k['items']) for k in x['builds'].values()),ally_mark=sum(len(k['marks']) for k in x['builds'].values()),
                reserve=len(x['party']),rear_support=int(str(core+3) in ally))
    for item in build['items']:growth['core_item_'+item]=1
    for mark in build['marks'].values():growth['core_imprint_'+mark]=1
    for relic in x['relic_ids']:growth['relic_'+relic]=1
    interactions={'damage_act'+str(a):int('damage' in flags),
                  'sustained_pressure':atk*amp*dur/(cap*health),'early_damage':int('damage' in flags and 'initiative' in flags),
                  'drum_exposure':int(okind=='drum' and core==first and not counter),
                  'ward_delay':int(okind=='ward' and not counter),'uncovered':pressure*int(exposed and core not in guard),
                  'lasting':dur/cap,'split_'+who:int(lead and core not in aligned)}
    for flag in ('damage','initiative','bastion','rebirth','vitality'):
        if flag in flags:interactions['medium_'+who+'_'+flag]=1
    info=dict(med=who,slot=slot,leader=lead,front=first,aligned=aligned,counter=counter,control=control,guard=guard,
              pressure=round(pressure,3),channel=round(channel,3),items=len(build['items']),hp=hero['hp'],atk=hero['atk'],
              morale=hero['morale'],earlier=atk_first,equipment=build['items'])
    return info,[base,heroes,enemy,lanevars,growth,interactions]

def matrix(rows,refit=False):
    blocks=[r['base' if refit else 'features'] for r in rows]
    labels=[sorted(set().union(*(r[i] for r in blocks))) for i in range(len(blocks[0]))]
    X=np.array([[b[j].get(k,0) for j,l in enumerate(labels) for k in l] for b in blocks],float)
    return X,labels

def fit(X,labels,y,tr,penalties,scale=1.):
    mu=X[tr].mean(axis=0)
    sd=X[tr].std(axis=0)
    denom=np.maximum(sd,np.where(np.max(np.abs(X[tr]),axis=0)<=1,.35,1.e-5))
    usable=(sd>1e-8)
    cols=np.array([j for j,l in enumerate(labels) for _ in l])
    lam=np.array(penalties)[cols]*scale
    active=(lam>0)&usable
    p=np.clip((X-mu)/denom,-5,5)*active
    gram=np.column_stack([np.ones(len(y)),p[:,active]])
    coef=old.fit_ridge(gram[tr],y[tr],np.r_[.001,lam[active]])
    weights=np.zeros(len(cols))
    weights[active]=coef[1:]
    logit=gram@coef
    params=dict(mean=mu.tolist(),scale=denom.tolist(),coef=weights.tolist(),intercept=float(coef[0]),labels=labels)
    return sigmoid(logit),params

def scores(rows,field):
    y=np.array([r['win'] for r in rows])
    p=np.array([r[field] for r in rows])
    loser=y==0
    called=p<.5
    diff=np.subtract.outer(p[~loser],p[loser])
    au=float(((diff>0)+.5*(diff==0)).mean()) if diff.size else None
    top=(len(rows)+9)//10
    ranks=np.argsort(p,kind='stable')
    hit=int(loser[ranks[:top]].sum())
    return dict(count=len(y),loss=int(loser.sum()),found=int(sum(loser&called)),false=int(sum(~loser&called)),
                missed=int(sum(loser&~called)),errors=int(sum(called!=loser)),brier=float(((p-y)**2).mean()),
                auc=au,top=top,hit=hit,mean=float(p.mean()),actual=float(y.mean()))

def compact(r):
    isboss=r['boss']
    f=r['features']
    who=r['info']['med']
    dy={'boss_'+who:1} if isboss else {}
    mech={'damage_act3':int(f[2].get('buff_damage') and r['a']==3 or 0)}
    if isboss:
        for flag in ('damage','rebirth','vitality','bastion','initiative'):
            if f[2].get('buff_'+flag):mech[who+'_'+flag]=1
    line={k:f[3][k] for k in ('core_pressure','line_count','against_leader','front_guard')}
    gear={k:v for k,v in f[4].items() if k.startswith('core_item_') or k.startswith('core_imprint_') or k=='core_shelter'}
    previous={k:f[6].get(k,0) for k in ('earlier_loss','rounds','no_transform','leader_hits')}
    return [dy,mech,line,gear,previous]

BASE=[1.5,30,22,30,36]
EXTRA=[10,20,20,20,40]
STRENGTHS=(0,.5,1.,2.,4.)

def inputs(rows):
    return matrix([{'features':r['base']+compact(r)} for r in rows])

def penalty(scale,drop=None):
    # Use only pre-fight configuration. History is a separate sensitivity check, never deployed.
    return BASE+[v*scale if (i<4 and i!=drop) or (i==4 and drop==4) else 0 for i,v in enumerate(EXTRA)]

def fit_cv(rows,robust=False):
    X,labs=inputs(rows)
    y=np.array([r['win'] for r in rows])
    boss=np.array([r['boss'] for r in rows])
    fold=np.array([(r['seed']-5000)//48 if robust else r['seed']%5 for r in rows])
    pred_cache={}
    def predictions(skip,k):
        ix=(tuple(sorted(skip)),k)
        if ix not in pred_cache:
            pred_cache[ix]=fit(X,labs,y,~np.isin(fold,skip),penalty(k))[0]
        return pred_cache[ix]
    def select(excluded):
        # No held-out outcomes are used here. Each inner test covers 48 complete starts.
        errors={}
        for k in STRENGTHS:
            se=[]
            for i in range(5):
                if i in excluded:continue
                val=(fold==i)&boss
                probs=predictions(excluded+[i],k)
                se.extend((probs[val]-y[val])**2)
            errors[k]=float(np.mean(se))
        return min(errors,key=errors.get)
    selected=[]
    for i in range(5):
        test=fold==i
        k=select([i])
        selected.append(k)
        scores_by_name={'new':predictions([i],k),'refit':predictions([i],0)}
        if not robust:
            for j in range(5):
                scores_by_name['omit'+str(j)]=fit(X,labs,y,~test,penalty(k,j))[0]
        for j in np.flatnonzero(test):
            for label,p in scores_by_name.items():
                rows[j][('check_' if robust else '')+label]=float(p[j])
    if robust:return selected
    k=select([])
    params=fit(X,labs,y,np.ones(len(rows),bool),penalty(k))[1]
    params.update(strength=k,selected=selected)
    return params

def forecast(params,state,ally,foe,previous=None):
    info,features=describe(state,ally,foe)
    features.append({})
    blocks=old.make_blocks(state,ally,foe,previous)+compact(dict(features=features,info=info,boss=state['type']=='boss'))
    x=np.array([blocks[j].get(k,0) for j,ks in enumerate(params['labels']) for k in ks])
    return float(sigmoid(np.clip((x-params['mean'])/params['scale'],-5,5)@params['coef']+params['intercept']))

def labels(rows,source,old_csv):
    # No old-model values or post-fight descriptions enter training, feature construction or tuning.
    with old_csv.open(encoding='utf-8-sig') as f:
        prior=list(csv.DictReader(f))
    games=load_games(source)
    facts={before(r,b)['key']:b for r in games for b in initial(r)}
    require(len(prior)==len(rows),'baseline missing')
    for x,r in zip(prior,rows):
        require((int(x['开局']),int(x['幕']),int(x['站']),int(x['首战获胜']))==(r['seed'],r['a'],r['d'],r['win']),'baseline mismatch')
        r['prior']=float(x['加入成长记录'])
        r['focus']=r['boss'] and r['prior']>=.5 and not r['win']
        r['secondary']=not r['win'] and float(x['再用独立试打校正'])>=.5
        b=facts[r['key']]
        r['review']=dict(passed=int(x['最终通过']),retry=int(x['重打次数']),rounds=b['rounds'],attacks=b['actions'],
                         knock=b['opening']['first_ko'],ult=b['opening']['full'],transforms=b.get('medium',{}).get('transform'),
                         gear=int(x['装备数']))
    require([sum(r[k] for r in rows) for k in ('focus','secondary')]==[31,31],'check old file')
    require(sum(r['focus'] and r['secondary'] for r in rows)==13,'overlap')

def cohort(rows):
    return dict(n=len(rows),loss=sum(1-r['win'] for r in rows),miss=sum(r['focus'] for r in rows),
                expected=sum(1-r['prior'] for r in rows),newExp=sum(1-r['new'] for r in rows),
                found=sum(r['new']<.5 and r['focus'] for r in rows))

def split(rows,test):
    return [cohort([r for r in rows if bool(test(r))==flag]) for flag in (True,False)]

def investigations(rows):
    conditions=[
        ('烛黎出战',lambda r:r['info']['med']=='烛黎'),
        ('敌方有伤害强化',lambda r:'伤害强化' in r['buffs']),
        ('烛黎遇伤害强化',lambda r:r['info']['med']=='烛黎' and '伤害强化' in r['buffs']),
        ('烛黎遇复生',lambda r:r['info']['med']=='烛黎' and '复生' in r['buffs']),
        ('通灵师大招带震荡',lambda r:r['features'][4].get('core_imprint_震荡')),
        ('全队穿戴不超过三件装备',lambda r:r['review']['gear']<=3),
        ('将领同路有三名我方队员',lambda r:len(r['info']['aligned'])==3),
        ('通灵师与将领同路',lambda r:r['info']['slot'] in r['info']['aligned']),
        ('本局此前丢过心',lambda r:r['features'][6]['earlier_loss']),
        ('本幕最近五战至少三战控过将领',lambda r:r['features'][6].get('leader_hits',0)>=.6),
        ('敌方总速度更高',lambda r:r['info']['earlier']),
        ('回看首回合没有击倒',lambda r:r['review']['knock']==0)]
    return [dict(label=k,groups=split(rows,fn)) for k,fn in conditions]

def match(r,winners):
    # A comparison example rather than an estimate of the causal effect. No outcomes or model scores in the distance.
    def distance(t):
        x,y=r['info'],t['info']
        return (3*(x['med']!=y['med'])+2*(r['order']!=t['order'])+len(set(r['buffs'])^set(t['buffs']))*.65+
                .25*len(set(r['features'][1])^set(t['features'][1]))+.5*(r['pattern']!=t['pattern'])+
                .35*(x['slot']!=y['slot'])+.35*(x['leader']!=y['leader'])+
                abs(x['items']-y['items'])*.25+.15*len(set(x['equipment'])^set(y['equipment'])))
    candidates=[x for x in winners if x['name']==r['name'] and x['seed']!=r['seed'] and x['a']==r['a']]
    return min(candidates,key=lambda t:(distance(t),t['key']))

def snapshot(r):
    keys='key a d name kind order buffs build pattern relics info prior new refit review win focus secondary'.split()
    return {k:r[k] for k in keys}

def group_interval(g,k1,k2):
    by=defaultdict(list)
    for r in g:by[r['seed']].append((r[k1]-r['win'])**2-(r[k2]-r['win'])**2)
    totals=np.array([[sum(a),len(a)] for a in by.values()])
    idx=np.random.default_rng(729).integers(0,len(by),(3000,len(by)))
    sums=totals[idx].sum(axis=1)
    return np.quantile(sums[:,0]/sums[:,1],[.025,.975]).tolist()

def metrics(g):
    tags=['prior','refit','new','check_refit','check_new']
    v={k:scores(g,k) for k in tags}
    alert=[]
    for cut in [.5,.3,.2,.1]:
        for k in ['prior','refit','new']:
            seen=[r for r in g if 1-r[k]>cut]
            alert.append([cut,k,len(seen),sum(not r['win'] for r in seen),sum(r['focus'] for r in seen),sum(r['win'] for r in seen)])
    return dict(table=v,threshold=alert,interval=group_interval(g,'new','refit'),
                changed=[sum(not r['win'] and (r['prior']>=.5)==a and (r['new']>=.5)==b for r in g)
                         for a,b in [(True,False),(False,True),(True,True),(False,False)]])

def analyze(rows):
    boss=[r for r in rows if r['boss']]
    late=[r for r in boss if r['a']>1]
    focus=[r for r in boss if r['focus']]
    secondary=[r for r in rows if r['secondary']]
    winners=[r for r in rows if r['win']]
    cases=[]
    for r in rows:
        if r['win'] or not (r['boss'] or r['secondary']):continue
        case=snapshot(r)
        case['peer']=snapshot(match(r,winners))
        case['delta']=[r['omit'+str(i)]-r['new'] for i in range(4)]
        case['matched']=cohort([q for q in rows if q['a']==r['a'] and q['name']==r['name'] and q['info']['med']==r['info']['med'] and q['seed']!=r['seed']])
        cases.append(case)
    impact=[]
    for j,label in enumerate(SECTIONS):
        k='omit'+str(j)
        v=scores(boss,k)
        impact.append(dict(name=label,base=v,interval=group_interval(boss,k,'new'),delta=v['brier']-scores(boss,'new')['brier']))
    bands=[]
    for lo,hi in [(0,.1),(.1,.2),(.2,.5),(.5,1)]:
        sub=[r for r in boss if lo<=1-r['new']<hi]
        bands.append(dict(lo=lo,hi=hi,**cohort(sub),passed=sum(r['review']['passed'] for r in sub if r['focus'])))
    return dict(cases=cases,bands=bands,features=investigations(late),impact=impact,misses=cohort(focus),
                sets={name:metrics(g) for name,g in [('全部首领',boss),('第二幕首领',[r for r in boss if r['a']==2]),('第三幕首领',[r for r in boss if r['a']==3]),('全部关卡',rows),('沿途普通与精英',[r for r in rows if not r['boss']])]},
                bosses={name:cohort([r for r in late if r['name']==name]) for name in sorted(set(r['name'] for r in late))},
                group_b=[len(secondary),sum(r['boss'] for r in secondary),sum(r['new']<.5 for r in secondary)],
                promoted=sum(r['new']<r['prior'] for r in focus),wonLater=sum(r['review']['passed'] for r in focus),
                strat=[(name,split([r for r in late if r['name']==name],lambda r:r['info']['med']=='烛黎')) for name in sorted(set(q['name'] for q in late))])


def export(rows,params,out):
    report=analyze(rows)
    out.mkdir(parents=True,exist_ok=True)
    payload=json.dumps(report,ensure_ascii=False,allow_nan=False,separators=(',',':')).replace('</','<\\/')
    template=Path(__file__).with_name('miss_view.html').read_text(encoding='utf8')
    (out/'首领漏报复盘.html').write_text(template.replace('/*DATA*/',payload),encoding='utf8')
    (out/'纯配置模型.json').write_text(json.dumps(params,ensure_ascii=False,allow_nan=False,indent=1),encoding='utf8')
    with (out/'首战逐场验证.csv').open('w',encoding='utf-8-sig',newline='') as f:
        w=csv.writer(f)
        w.writerow(['开局','幕','站','敌阵','类型','号令','增益','队伍','原首战失利','原配置失利概率','同口径重训失利概率','新版失利概率',
                    '新版预警','新版误报','新版漏报','原31场首领漏报','另31场全关卡漏报','连续分组重训失利概率','连续分组新版失利概率',
                    '去掉通灵师首领差异','去掉组合','去掉同路压力','去掉核心配装保护','额外加入此前实战'])
        for r in rows:
            w.writerow([r['seed'],r['a'],r['d'],r['name'],r['kind'],r['order'],'、'.join(r['buffs']),r['build'],1-r['win'],
                        1-r['prior'],1-r['refit'],1-r['new'],int(r['new']<.5),int(r['new']<.5 and r['win']),int(r['new']>=.5 and not r['win']),
                        int(r['focus']),int(r['secondary']),1-r['check_refit'],1-r['check_new'],*[1-r['omit'+str(i)] for i in range(5)]])
    with (out/'原31场首领漏报.csv').open('w',encoding='utf-8-sig',newline='') as f:
        w=csv.writer(f)
        w.writerow(['开局','幕','首领','通灵师','通灵师位置','将领位置','号令','敌方增益','原失利概率','新版失利概率','新版判断','后来重打通过','首回合击倒','首回合大招','队伍',
                    '同首领同通灵师其他遭遇','其中失败','胜局编号','胜局通灵师','胜局号令','胜局增益','胜局配置','去掉通灵师差异前后风险差','去掉组合前后风险差','去掉同路前后风险差','去掉配装保护前后风险差'])
        for r in report['cases']:
            if not r['focus']:continue
            i=r['info'];p=r['peer']
            w.writerow([r['key'][:4],r['a'],r['name'],i['med'],i['slot'],i['leader'],r['order'],'、'.join(r['buffs']),1-r['prior'],1-r['new'],
                        '已预警' if r['new']<.5 else '仍漏报',r['review']['passed'],r['review']['knock'],r['review']['ult'],r['build'],
                        r['matched']['n'],r['matched']['loss'],p['key'][:4],p['info']['med'],p['order'],'、'.join(p['buffs']),p['build'],*r['delta']])
    return report

def main():
    p=argparse.ArgumentParser()
    p.add_argument('--raw',type=Path,required=True)
    p.add_argument('--old',type=Path,required=True)
    p.add_argument('--output',type=Path,required=True)
    opt=p.parse_args()
    rows=read(opt.raw,opt.old/'计算记录.zip')
    model=fit_cv(rows)
    model['alternative']=fit_cv(rows,True)
    labels(rows,opt.raw,opt.old/'首战预测.csv')
    result=export(rows,model,opt.output)
    print('Reproduced starts, first fights and focus',len(set(r['seed'] for r in rows)),len(rows),result['misses'])
    print('Boss detection',result['sets']['全部首领']['table']['new'])

if __name__=='__main__':main()




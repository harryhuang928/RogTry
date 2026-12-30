"""Independent combat ratings. Train on reference battles, validate on unseen runs.
The rating functions take one lineup each. Only the matchup head sees both.
"""
import os
for v in ('OPENBLAS_NUM_THREADS','MKL_NUM_THREADS','OMP_NUM_THREADS'):os.environ[v]='1'
import numpy as np
from pathlib import Path
import json,math,zipfile,sys,hashlib,argparse
from collections import defaultdict,Counter
from statistics import mean
from power_data import (collect,readstats,raw,verify_panel,WORK,OUT,PREV,ARMS,train,
                        check,encode,assemble,pid,read,write,references,ARCHIVE)
from power_features import (characterize,player_features,enemy_features,matchup,eligible,OPENERS)
from power_match import fit_head,correction

def sig(x):return 1/(1+np.exp(-np.clip(x,-35,35)))
def logit(p):return math.log(p/(1-p))
def fit(rows,y,reg,offset=None,weights=None):
    keys=sorted(set().union(*(r.keys() for r in rows)))
    x=np.array([[r.get(k,0.) for k in keys] for r in rows],float)
    sd=np.maximum(.25,x.std(axis=0))
    mu=x.mean(axis=0)
    x=np.column_stack((np.ones(len(rows)),(x-mu)/sd))
    offset=np.zeros(len(rows)) if offset is None else np.asarray(offset)
    y=np.asarray(y)
    weights=np.ones(len(rows)) if weights is None else np.asarray(weights)
    beta=np.zeros(x.shape[1])
    penalty=np.full(len(beta),float(reg))
    penalty[0]=.001
    for j in range(50):
        p=sig(x@beta+offset)
        h=(x.T*(weights*p*(1-p)))@x+np.diag(penalty)
        step=np.linalg.solve(h,x.T@(weights*(y-p))-beta*penalty)
        beta+=step
        if abs(step).max()<1e-7:break
    else:raise RuntimeError('logit convergence')
    slopes=beta[1:]/sd
    return dict(intercept=float(beta[0]-slopes@mu),coef=dict(zip(keys,slopes.tolist())))

def dot(w,d):
    return sum(w.get(k,0)*v for k,v in d.items())
def linear(model,d):
    return model['intercept']+dot(model['coef'],d)
def soft(win,margin):
    # A clean win and a desperate win are distinct, including at win-rate ceilings.
    return .65*win+.35*(1+margin)/2

def panel_data(frames,ps,es,anchors,fights):
    reference=[]
    hold=[]
    chest={}
    training_foes={f['e'] for (seed,t),f in frames.items() if train(seed) and 'e' in f}|set(map(pid,anchors))
    refs=list(map(pid,references(fights)))
    # Shared six fixed opponents, using the original stored HP margins.
    fixed=set()
    for (seed,t),b in sorted(fights.items(),key=lambda pair:not train(pair[0][0])):
        if 'sample' not in b or frames[seed,t]['actual'] in fixed: continue
        fixed.add(frames[seed,t]['actual'])
        margins=b['sample']['margins']
        check(len(margins)==12,'reference panel')
        for z,m in enumerate(margins):
            item=(frames[seed,t]['actual'],pid(anchors[z//2]),int(m>0),m)
            (reference if train(seed) else hold).append(item)
    # Every enemy faces an identical panel. Exclude previously unseen configurations.
    seen=set()
    for i in range(20):
        for x,y,s,w,m in verify_panel(i):
            check(x==refs[(s-3100000)%4] and (x,y) not in seen and y in es,'fixed player panel')
            seen.add((x,y))
            (reference if y in training_foes else hold).append((x,y,w,m))
    check(len(seen)==len(es)*4,'incomplete enemy panel')
    for i in range(40,60):
        for x,y,s,w,m in verify_panel(i):
            seed=5000+(s-12000000)//1000
            check(5000<=seed<5240 and y==pid(anchors[s%100%20]) and x in ps,'fixed enemy panel')
            (reference if train(seed) else hold).append((x,y,w,m))
            if s%100>=20:
                chest.setdefault(s,[]).append((x,y,w,m))
    known={(x,y) for x,y,w,m in reference}
    return reference,[r for r in hold if r[:2] not in known],chest

def relic_value(chest,frames,ps,profiles):
    # Same player, same opponent, same RNG, only the new relic changes.
    samples=defaultdict(list)
    for s,group in chest.items():
        seed=5000+(s-12000000)//1000
        t=(s%1000//100)*16+9
        frame=frames[seed,t]
        check(len(group)==4,'paired chest trials')
        for j,arm in enumerate(('base','actual')):
            left,right=group[2*j:2*j+2]
            x,y=left[0],right[0]
            check((x,y)==(frame['pre_'+arm],frame[arm]) and left[1]==right[1],'chest mismatch')
            relic,=set(ps[y]['relic_ids'])-set(ps[x]['relic_ids'])
            if train(seed) and profiles[x]['elig'].get(relic,True):
                samples[relic].append((soft(*left[2:]),soft(*right[2:])))
    # Pool rare relics lightly with the observed mean. Never require a positive effect.
    pool=[q for values in samples.values() for q in values]
    averages=[mean(x) for x in zip(*pool)]
    result={}
    for relic,values in samples.items():
        a,b=[(sum(x)+24*avg)/(len(x)+24) for x,avg in zip(zip(*values),averages)]
        result[relic]=dict(n=len(values),log_effect=logit(b)-logit(a),
            before=mean(x[0] for x in values),after=mean(x[1] for x in values))
    return result

def effect(relics,profile):
    return sum(relics[r]['log_effect'] for r in profile['relics'] if r in relics and profile['elig'].get(r,True))
def p_info(p,units):
    return dict(features=player_features(p,units),elig=eligible(characterize(units,OPENERS.intersection(p['relic_ids'])),p['relic_ids']),
                relics=p['relic_ids'],combat=characterize(units,p['relic_ids']))
def e_info(e,units):
    return dict(features=enemy_features(e,units),combat=characterize(units,buffs=e['buffs']))
def fit_side(reference,pf,ef,relics,anchors):
    # Aggregate duplicate pairings for an exact smaller binomial fit.
    labels=defaultdict(list)
    for x,y,w,m in reference:labels[x,y].append(soft(w,m))
    vectors=[];targets=[];offset=[];weights=[]
    for (x,y),values in labels.items():
        row={'p/'+k:v for k,v in pf[x]['features'].items()}
        row.update({'e/'+k:-v for k,v in ef[y]['features'].items()})
        vectors.append(row);targets.append(mean(values));weights.append(len(values))
        offset.append(effect(relics,pf[x]))
    fit_joint=fit(vectors,targets,80,offset,weights)
    co=fit_joint['coef']
    wp={k[2:]:v for k,v in co.items() if k.startswith('p/')}
    we={k[2:]:v for k,v in co.items() if k.startswith('e/')}
    # Fix the arbitrary additive origin using only the six public anchors.
    center=mean(dot(we,ef[pid(e)]['features']) for e in anchors)
    return dict(player=dict(coef=wp,intercept=fit_joint['intercept']-center),
                enemy=dict(coef=we,intercept=-center),relics=relics)

def rate_player(model,profile):
    return linear(model['player'],profile['features'])+effect(model['relics'],profile)
def rate_enemy(model,profile):
    return linear(model['enemy'],profile['features'])
def display(v):
    # Fixed, strictly increasing transformation of BOTH sides. No per-act rescaling.
    return 2000/(1+math.exp(-v/1.7))
def matchup_row(p,e,delta,enemy):
    return dict(matchup(p['combat'],e['combat'],enemy),gap=delta)

def context_row(p,e,vec,enemy):
    # Resolve threshold effects using only pre-fight attributes. No policy ID,
    # station, campaign seed, win count, prior damage or trial appears here.
    d=vec.copy()
    for name,profile in [('p/',p),('e/',e)]:
        for k,val in profile['features'].items():
            if k.startswith(('formation:','buff:','order:','role:')) or k in {
                    'hp','speed','lanes','ward','medium','normal','ultimate','link_damage','burst',
                    'core_safe','items','magic','cc','order_cover','order_attack','protected','hero_hp'}:
                d[name+k]=val
    d['boss']=int(enemy['type']=='boss')
    return d

def ratings_calibration(ref,model,left,right):
    # A diagnostic target distinct from the campaign win predictor.
    raw=[(float(sig(left[x]-right[y])),soft(w,m)) for x,y,w,m in ref]
    return dict(n=len(raw),mae=mean(abs(v-t) for v,t in raw),constant=mean(abs(.5-t) for v,t in raw))

def campaign_trials(frames,fights):
    with zipfile.ZipFile(PREV/'三组配对复盘.zip') as z:
        check(z.read('source.sha256').decode()==hashlib.sha256(ARCHIVE.read_bytes()).hexdigest(),'original source')
        games=[g for n in sorted(z.namelist()) if n.endswith('.jsonl') for g in map(json.loads,z.read(n).splitlines())]
    with zipfile.ZipFile(PREV.parent/'RogTry-four-models-240'/'计算记录.zip') as z:
        check(z.read('input.sha256').decode()==hashlib.sha256(ARCHIVE.read_bytes()).hexdigest(),'trials source')
        observed={v['key']:v for n in z.namelist() if n.endswith('.jsonl') for v in map(json.loads,z.read(n).splitlines())}
    labels={}
    for game in games:
        for r in game['cases']:
            spec=r['id']
            seed,act,station=map(int,spec['key'].split('-'))
            k=seed,(act-1)*16+station
            b=fights[k]
            raw=observed[spec['key']]
            check(raw['audit']==[int(b['outcome']=='victory'),b['actions']] and
                  spec['roll']==str(b['roll']) and frames[k].get('e') and game['seed']==seed,'trials')
            labels[k]=dict(base=r['base']['trials'],built=r['built']['trials'],actual=[raw['audit'][0]]+raw['trials'][:3])
            check(all(len(a)==4 and set(a)<={0,1} for a in labels[k].values()),'four trials')
    check(set(labels)==set(fights) and len(labels)==6487,'campaign coverage')
    return labels

def stats(rows,column='prediction'):
    if not rows:return {'n':0}
    probs=np.array([r[column] for r in rows])
    actual=np.array([r['wins']/4 for r in rows])
    first=np.array([r['first'] for r in rows])
    yes=probs>=.5
    brier=lambda p,y:float(np.mean((p-y)**2+y*(1-y)))
    high=np.argsort(probs,kind='stable')[:math.ceil(len(probs)*.1)]
    return dict(n=len(rows),mean=float(probs.mean()),observed=float(actual.mean()),riskCount=len(high),riskLoss=int(sum(1-first[high])),
        brier=brier(probs,actual),brierFirst=brier(probs,first),rateFirst=float(first.mean()),
        errorFirst=int(sum(yes!=first)),miss=int(sum(yes&(first==0))),falseAlarm=int(sum(~yes&(first==1))),
        loss=int(sum(1-first)),mae4=float(np.mean(abs(probs-actual))),
        allWin=brier(1,actual))
def learn_match(frames,fights,labels,pf,ef,es,left,right):
    cases=[]
    for key in sorted(fights):
        g,t=key
        f=frames[key]
        e=f['e']
        for a in ARMS:
            p=f[a]
            vec=matchup_row(pf[p],ef[e],left[p]-right[e],es[e])
            y=labels[key][a]
            cases.append((g,t,a,vec,y,context_row(pf[p],ef[e],vec,es[e])))
    training=[(v,sum(y)/4.) for g,t,a,v,y,_ in cases if train(g)]
    features,targets=zip(*training)
    plain=fit([{'gap':r['gap']} for r in features],targets,1.)
    full=fit(features,targets,9.)
    contexts=[c for g,t,a,v,y,c in cases if train(g)]
    trees=fit_head(contexts,targets,[linear(full,v) for v in features])
    check(plain['coef']['gap']>0 and full['coef']['gap']>0,'direction of score gap')
    predictions=[]
    for g,t,a,v,y,c in cases:
        b=fights[g,t]
        pr=linear(full,v)+correction(trees,c)
        predictions.append(dict(seed=g,t=t,arm=a,kind=b['type'],enemy=b['label'],first=y[0],wins=sum(y),
            gapOnly=float(sig(linear(plain,v))),prediction=float(sig(pr)),matchLogit=pr-full['intercept']-full['coef']['gap']*v['gap']))
    held=[r for r in predictions if not train(r['seed'])]
    result={}
    for arm in (*ARMS,'all','boss'):
        rows=[r for r in held if arm=='all' or r['arm']==arm or (arm=='boss' and r['arm']=='actual' and r['kind']=='boss')]
        result[arm]=dict(gap=stats(rows,'gapOnly'),full=stats(rows))
    check(len({r['seed'] for r in held})==48,'holdout')
    return dict(gap=plain,full=full,trees=trees),predictions,result

def trajectory(frames,left,right,pred):
    seq={}
    probs={(r['seed'],r['t'],r['arm']):r for r in pred}
    for (g,t),f in sorted(frames.items()):
        aligned={k:display(left[v]) for k,v in f.items() if k!='e'}
        r=dict(seed=g,t=t,act=(t-1)//16+1,step=(t-1)%16+1,**aligned)
        if 'e' in f:
            r['enemy']=display(right[f['e']])
            r['chances']={a:probs[g,t,a]['prediction'] for a in ARMS}
        else:r['enemy']=None
        r['buildGain']=r['built']-r['base']
        r['formationGain']=r['actual']-r['built']
        seq[g,t]=r
    return seq
def diagnostics(seq,frames,fights,ps,pred):
    # Same loadout must remain invariant when its enemy changes.
    changes=0
    for (g,t),f in frames.items():
        if 'e' not in f:continue
        previous=frames.get((g,t-1),{})
        if 'e' in previous and previous['actual']==f['actual'] and previous['e']!=f['e']:
            changes+=1
            check(seq[g,t]['actual']==seq[g,t-1]['actual'],'opponent changed party score')
    check(frames[5135,32]['actual']==frames[5135,33]['actual'] and
          seq[5135,32]['actual']==seq[5135,33]['actual'],'5135')
    identical=[r for k,r in seq.items() if r['enemy'] is not None and frames[k]['built']==frames[k]['actual']]
    check(len(identical)>=30 and all(r['formationGain']==0 and r['chances']['built']==r['chances']['actual'] for r in identical),'same formation')
    result={'unchangedAcrossEnemies':changes,'sameLayout':len(identical),'chests':{},'examples':{}}
    for t in (9,25,41):
        chests=[r for r in seq.values() if r['t']==t]
        result['chests'][t]={}
        for a in ARMS:
            x=[r['pre_'+a] for r in chests]
            y=[r[a] for r in chests]
            result['chests'][t][a]=dict(n=len(x),before=mean(x),after=mean(y),delta=mean(b-c for b,c in zip(y,x)),
                higher=sum(b>c for b,c in zip(y,x)),same=sum(b==c for b,c in zip(y,x)))
    for key in [(5135,32),(5135,33),(5055,18),(5038,37),(5059,31)]:
        result['examples'][str(key)]=seq[key]
    return result

def summary(seq):
    report=[]
    for t in range(1,49):
        rows=[r for r in seq.values() if r['t']==t]
        fought=[r for r in rows if r['enemy'] is not None]
        row=dict(t=t,arrived=len(rows),n=len(fought),enemy=mean(r['enemy'] for r in fought) if fought else None,
                 **{a:mean(r[a] for r in rows) for a in ARMS})
        row['paired']={a:mean(r[a] for r in fought) for a in ARMS} if fought else {}
        if t%16==9:row['before']={a:mean(r['pre_'+a] for r in rows) for a in ARMS}
        report.append(row)
    check(sum(f['n'] for f in report)==6487 and [f['t'] for f in report if not f['n']]==[9,25,41],'graph')
    return report
def main():
    OUT.mkdir(exist_ok=True)
    games,fights,anchors=raw()
    frames,ps,es=collect()
    print('loadouts',len(ps),len(es),flush=True)
    inputs=readstats(ps,es)
    pf={k:p_info(p,assemble(p,inputs)) for k,p in ps.items()}
    ef={k:e_info(e,inputs[k]) for k,e in es.items()}
    print('profiles ok',flush=True)
    reference,hold,chest=panel_data(frames,ps,es,anchors,fights)
    relics=relic_value(chest,frames,ps,pf)
    model=fit_side(reference,pf,ef,relics,anchors)
    left={k:rate_player(model,x) for k,x in pf.items()}
    right={k:rate_enemy(model,x) for k,x in ef.items()}
    audit={'referenceTrain':len(reference),'referenceHoldout':ratings_calibration(hold,model,left,right)}
    print('calibrated',audit,flush=True)
    labels=campaign_trials(frames,fights)
    head,pred,metrics=learn_match(frames,fights,labels,pf,ef,es,left,right)
    model['probability']=head
    model['scale']=dict(maximum=2000,divisor=1.7)
    model['anchorEnemies']=anchors
    model['anchorPlayers']=references(fights)
    model['trainSeeds']=[g['seed'] for g in games if train(g['seed'])]
    seq=trajectory(frames,left,right,pred)
    audit.update(diagnostics(seq,frames,fights,ps,pred))
    audit.update(validation=metrics,stations=summary(seq))
    print('held out',metrics['all'],metrics['actual'],flush=True)
    for path,obj in [('独立战力模型',model),('验证与逐站统计',audit)]:
        (OUT/(path+'.json')).write_text(json.dumps(obj,ensure_ascii=False,indent=1,allow_nan=False),encoding='utf8')
    with zipfile.ZipFile(OUT/'战力和预测明细.zip','w',zipfile.ZIP_DEFLATED) as z:
        for key,values in [('stations',seq.values()),('predictions',pred)]:
            z.writestr(key+'.jsonl','\n'.join(encode(r) for r in values))
        for key,objects in [('players',ps),('opponents',es)]:
            z.writestr(key+'.json',encode(objects))
        z.writestr('states.jsonl','\n'.join(encode(dict(seed=g,t=t,**f)) for (g,t),f in sorted(frames.items())))
    print('verified',len(seq),'snapshots',len(pred),'predictions')
if __name__=='__main__':main()


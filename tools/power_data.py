"""Offline data builder for the independent ratings. No saves or live game state."""
from pathlib import Path
from collections import defaultdict
import concurrent.futures, hashlib, json, zipfile, argparse, subprocess, random
from decision_replay import ARCHIVE, OUTPUT as PREV, ROOT, initial, load_games, name

WORK=ROOT/'.godot'/'independent'
OUT=PREV.parent/'RogTry-independent-240'
ARMS=('base','built','actual')
PF='party pattern grades builds relic_ids'.split()
EF='act row type enemy order buffs'.split()
def check(ok,info):
    if not ok: raise ValueError(info)
def encode(v):return json.dumps(v,sort_keys=True,ensure_ascii=False,separators=(',',':'),allow_nan=False)
def pid(v):return hashlib.sha256(encode(v).encode()).hexdigest()[:20]
def read(path):return list(map(json.loads,path.read_bytes().splitlines()))
def write(path,rows):path.write_text(''.join(encode(r)+'\n' for r in rows),encoding='utf8')
def train(seed):return seed%5!=4
def player(b):
    p={k:b[k] for k in PF}
    p['builds']={k:dict(v,items=sorted(v['items'])) for k,v in p['builds'].items()}
    p['relic_ids']=sorted(p['relic_ids'])
    return p
def enemy(b):return {k:b[k] for k in EF}
def pos(g,b):return g['seed'],(b['act']-1)*16+b['row']
def raw():
    games=load_games(ARCHIVE)
    with zipfile.ZipFile(ARCHIVE) as z:
        bank=json.loads(z.read('party240-00.jsonl').splitlines()[0])['bank']
    anchors=[dict(act=e['act'],row=e['row'],type=e['kind'],enemy=e['id'],order=e['order'],buffs=e['buffs']) for e in bank]
    fights={pos(g,b):b for g in games for b in initial(g)}
    check(len(fights)==6487 and sum(train(g['seed']) for g in games)==192,'cohort')
    return games,fights,anchors
def references(fights):
    refs=[]
    for seed,t,cross in [(5000,4,False),(5001,16,True),(5002,32,True),(5003,48,False)]:
        p=player(fights[seed,t])
        if cross:
            p['pattern']='十字阵'
            p['party']=dict(zip(['2','4','5','6','8'],sorted(p['party'].values())))
        refs.append(p)
    return refs
def opponent_probes():
    _,fights,anchors=raw()
    refs=references(fights)
    # Every enemy plays the same four benchmark teams. One panel for all acts.
    candidates={pid(e):e for e in [enemy(b) for b in fights.values()]+anchors}
    for i,(key,e) in enumerate(sorted(candidates.items())):
        for j,p in enumerate(refs):
            yield p,e,3100000+4*i+j
def panel(seq,start,chunks):
    tests=[[] for _ in range(chunks)]
    for i,(p,e,roll) in enumerate(seq):tests[i%chunks].append((p,e,roll))
    for n,group in enumerate(tests,start):
        bank={'p':{},'e':{}}
        lines=[]
        for p,e,roll in group:
            x,y=pid(p),pid(e)
            bank['p'][x]=p
            bank['e'][y]=e
            lines.append([x,y,roll])
        write(WORK/f'tests{n}.jsonl',[bank]+lines)
    print('panel',start,'fights',sum(map(len,tests)),flush=True)
    return [(str(i),) for i in range(start,start+chunks)]
def verify_panel(n):
    header,*a=read(WORK/f'tests{n}.jsonl')
    r=read(WORK/f'scores{n}.jsonl')
    check([[x,y,int(s)] for x,y,s in a]==[v[:3] for v in r] and all(w in [0,1] and -1<=m<=1 for x,y,s,w,m in r),('panel',n,len(r)))
    return r
def launch(opt,script,args):
    n=args[0]
    stem=WORK/f'{script}{n}'
    with stem.with_suffix('.out').open('wb') as out,stem.with_suffix('.err').open('wb') as err:
        code=subprocess.run([opt.godot,'--headless','--single-threaded-scene','--log-file',str(stem.with_suffix('.log')),
            '--path',str(ROOT),'--script',f'res://tests/{script}.gd','--',*args],stdout=out,stderr=err,timeout=500).returncode
    errors=stem.with_suffix('.err').read_text(encoding='utf8')
    if code or errors.strip():raise RuntimeError((script,n,code,errors[:720]))
    if script=='power_panel':verify_panel(n)
    print('verified',script,n,flush=True)
def run(opt,script,jobs):
    with concurrent.futures.ThreadPoolExecutor(max_workers=opt.workers) as pool:
        tasks=[pool.submit(launch,opt,script,args) for args in jobs]
        for t in concurrent.futures.as_completed(tasks):t.result()
def snapshots(opt):
    with zipfile.ZipFile(PREV/'三组配对复盘.zip') as z:
        check(z.read('source.sha256').decode()==hashlib.sha256(ARCHIVE.read_bytes()).hexdigest(),'source')
        for seed in range(5000,5240,4):
            name=f'{seed}.jsonl'
            dest=WORK.parent/'decisions'/name
            dest.parent.mkdir(exist_ok=True)
            if not dest.exists():dest.write_bytes(z.read(name))
            check(dest.read_bytes()==z.read(name),'local archive differs')
    run(opt,'independent_snapshots',[(str(s),'4') for s in range(5000,5240,4)])
    archive=collect()
    print('verified frames',len(archive[0]),'panels',len(archive[1]),len(archive[2]))

def collect(lo=5000,hi=5240):
    games,fights,anchors=raw()
    frames={}
    ps,es={},{}
    def add(p):
        x=player(p)
        k=pid(x)
        ps[k]=x
        return k
    for p in references(fights):add(p)
    for e in anchors:es[pid(e)]=e
    allruns=[r for i in range(lo,hi,4) for r in read(WORK/f'snap{i}.jsonl')]
    check(len(allruns)==hi-lo,'snapshots')
    for g,run in zip(games[lo-5000:hi-5000],allruns):
        seed=g['seed']
        check(seed==run['seed'] and len(run['frames'])==pos(g,g['fights'][-1])[1],seed)
        for t,v in enumerate(run['frames'],1):
            key=(seed,t)
            check(t==(v['act']-1)*16+v['row'],key)
            f={a:add(v[a]) for a in ARMS}
            b=fights.get(key)
            if b:
                check(player(b)==ps[f['actual']],('loadout',key))
                e=enemy(b)
                f['e']=pid(e)
                es[f['e']]=e
            if v['row']==9:
                check(not b,key)
                for a in ARMS:
                    prev=v['pre_'+a]
                    check(prev['relic_ids']+v[a]['relic_ids'][-1:]==v[a]['relic_ids'] and
                          all(prev[k]==v[a][k] for k in PF if k!='relic_ids'),('chest',key))
                    f['pre_'+a]=add(prev)
            frames[key]=f
    return frames,ps,es

def ally_probes(lo=5000,hi=5240):
    # A stable, preselected enemy panel. Vary level within each act independently
    # of actual fight results. Pair both sides of each chest with identical RNG.
    frames,ps,es=collect(lo,hi)
    _,_,anchors=raw()
    for seed in range(lo,hi):
        for act in range(3):
            available=[t for t in range(1+16*act,17+16*act) if (seed,t) in frames]
            if not available:continue
            rng=random.Random(50000+seed*3+act)
            frame=frames[seed,rng.choice(available)]
            salt=12000000+(seed-5000)*1000+act*100
            for j,e in enumerate(anchors):
                for a in ('base','built'):yield ps[frame[a]],e,salt+j
            chest=frames.get((seed,9+16*act))
            if not chest:continue
            for j in (1,2,3,4,5):
                # Three rotating opponents spanning the bank, shared across arms.
                if j not in rng_static(seed,act):continue
                for a in ('base','actual'):
                    for prefix in ('pre_',''):
                        yield ps[chest[prefix+a]],anchors[j],salt+20+j

def rng_static(seed,act):
    return random.Random(seed*31+act).sample([1,2,3,4,5],3)

def unit_record(p,idx):
    k=str(idx)
    return {'party':{'2':idx},'pattern':'十字阵','grades':{k:p['grades'][k]},
            'builds':{k:p['builds'][k]},'relic_ids':[]}
def profile_jobs(ps,es):
    records={}
    for k,p in ps.items():
        for idx in p['party'].values():
            v=unit_record(p,idx)
            records[pid(v)]=v
    checks={k:ps[k] for k in sorted(ps)[::160]}
    rows=[{'key':k,'p':v} for k,v in {**records,**checks}.items()]
    rows+=[{'key':k,'e':e} for k,e in es.items()]
    return rows,checks
def profiles(opt):
    frames,ps,es=collect()
    rows,checks=profile_jobs(ps,es)
    print('units + checks + enemies',len(rows),len(checks),flush=True)
    for i in range(12):write(WORK/f'profiles{i}.jsonl',rows[i::12])
    run(opt,'power_profiles',[(str(i),) for i in range(12)])
    stats=readstats(ps,es)
    print('profiles checked',len(stats))

def assemble(p,stats):
    units={slot:stats[pid(unit_record(p,idx))]['2'] for slot,idx in p['party'].items()}
    hp=sum(u['hero_hp'] for u in units.values())
    return {slot:dict(u,entry_hp=int(u['entry_hp']+hp-u['hero_hp'])) for slot,u in units.items()}

def readstats(ps,es):
    rows,checks=profile_jobs(ps,es)
    source={v['key']:v for v in rows}
    stats={}
    for i in range(12):
        inp=read(WORK/f'profiles{i}.jsonl')
        output=read(WORK/f'stats{i}.jsonl')
        check([x['key'] for x in inp]==[x['key'] for x in output] and all(source[r['key']]==r for r in inp),'profile key mismatch')
        for r in output:stats[r['key']]=r['units']
    check(set(source)==set(stats),'profile incomplete')
    for k,p in checks.items():
        result=assemble(p,stats)
        check(result==stats[k],('team reassembly mismatch',k,[(s,a) for s in result for a in result[s] if result[s][a]!=stats[k][s][a]][:8]))
    return stats

def main():
    parser=argparse.ArgumentParser()
    parser.add_argument('task',choices=['opponents','snapshot','allies','profiles'])
    parser.add_argument('--godot',default='godot')
    parser.add_argument('--workers',type=int,default=4)
    parser.add_argument('--first',type=int,default=0)
    parser.add_argument('--end',type=int,default=20)
    opt=parser.parse_args()
    WORK.mkdir(parents=True,exist_ok=True)
    if opt.task=='opponents':run(opt,'power_panel',panel(opponent_probes(),0,20))
    elif opt.task=='snapshot':snapshots(opt)
    elif opt.task=='allies':
        jobs=[]
        for i in range(opt.first,opt.end):
            jobs.extend(panel(ally_probes(5000+12*i,5012+12*i),40+i,1))
        run(opt,'power_panel',jobs)
    elif opt.task=='profiles':profiles(opt)

if __name__=='__main__':main()

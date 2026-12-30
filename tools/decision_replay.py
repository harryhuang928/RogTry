"""Reproduce the paired test with the existing 240 seeds, no user saves."""
from pathlib import Path
import argparse, json, zipfile, hashlib, subprocess, concurrent.futures
from four_replay import ROOT, load_games, initial, name

HERE=ROOT/'.godot'/'decisions'
EXPORT=ROOT.parents[1]/'outputs'
ARCHIVE=EXPORT/'RogTry-selective-240'/'模拟原始记录.zip'
MODEL=EXPORT/'RogTry-four-models-240'/'计算记录.zip'
OUTPUT=EXPORT/'RogTry-decisions-240'
BATCH=4

def validate(g,r):
    if r["seed"]!=g["seed"] or r["audit"]!=[[b[k] for k in
        "act row enemy party pattern outcome actions order buffs grades gold".split()] for b in g["fights"]]:
        raise ValueError(("Original replay mismatch",g["seed"]))
    battles=initial(g)
    if len(battles)!=len(r['cases']): raise ValueError('Missing battles')
    for b,v in zip(battles,r['cases']):
        tag=dict(key=name(g,b),roll=str(b['roll']),**{k:b[k] for k in ('enemy','order','buffs','type')})
        if tag!=v["id"]: raise ValueError((tag,v['id']))
        for policy in ('base','built'):
            arm=v[policy]
            if not 1<=len(arm["party"])<=5 or len(arm["trials"])!=4 or set(arm['trials'])-{0,1}:
                raise ValueError((tag,arm))
        if v["built"]["relics"]!=b["relic_ids"]: raise ValueError("Changed relics")

def batch(i,opt,games):
    first=games[0]['seed']
    stem=HERE/str(first)
    file=stem.with_suffix('.jsonl')
    if not opt.resume or not file.exists() or len(file.read_bytes().splitlines())!=len(games):
        with stem.with_suffix('.out').open('wb') as out,stem.with_suffix('.err').open('wb') as err:
            code=subprocess.run([opt.godot,'--headless','--single-threaded-scene','--log-file',str(stem.with_suffix('.log')),
                '--path',str(ROOT),'--script','res://tests/decision_replay.gd','--',str(first),str(len(games))],
                stdout=out,stderr=err,timeout=650).returncode
        if code:raise ValueError((first,code,stem.with_suffix('.err').read_text(encoding='utf8')[:800]))
    errors=stem.with_suffix('.err').read_text(encoding='utf8')
    result=[json.loads(s) for s in file.read_bytes().splitlines()]
    if errors.strip() or len(result)!=len(games): raise ValueError((first,errors[:800],len(result)))
    for g,r in zip(games,result): validate(g,r)
    print('verified',first,len(result),sum(len(r["cases"]) for r in result),flush=True)

def archived():
    with zipfile.ZipFile(MODEL) as z:
        if z.read("input.sha256").decode()!=hashlib.sha256(ARCHIVE.read_bytes()).hexdigest():
            raise ValueError("Not the same cohort")
        trials={row["key"]:row for file in z.namelist() if file.endswith(".jsonl")
                for row in map(json.loads,z.read(file).splitlines())}
    if len(trials)!=6487: raise ValueError('Missing recorded trials')
    return trials

def verify_pair(v,b,m):
    if m['audit']!=[int(b['outcome']=='victory'),b['actions']] or v['id']['key']!=m['key']:
        raise ValueError(m['key'])
    actual=[m['audit'][0]]+m['trials'][:3]
    if b['pattern']=='十字阵' and b['party']==v['built']['party'] and actual!=v['built']['trials']:
        raise ValueError(("Same party different result",m['key']))
    return actual

if __name__=='__main__':
    parser=argparse.ArgumentParser()
    parser.add_argument('--godot',default='godot')
    parser.add_argument('--workers',default=5,type=int)
    parser.add_argument('--resume',action='store_true')
    opt=parser.parse_args()
    HERE.mkdir(parents=True,exist_ok=True)
    games=load_games(ARCHIVE)
    trials=archived()
    with concurrent.futures.ThreadPoolExecutor(max_workers=opt.workers) as pool:
        jobs=[pool.submit(batch,i,opt,games[i:i+BATCH]) for i in range(0,len(games),BATCH)]
        for job in concurrent.futures.as_completed(jobs):job.result()
    OUTPUT.mkdir(exist_ok=True)
    with zipfile.ZipFile(OUTPUT/'三组配对复盘.zip','w',zipfile.ZIP_DEFLATED) as z:
        for i in range(0,len(games),BATCH):
            file=HERE/f"{games[i]['seed']}.jsonl"
            for g,r in zip(games[i:i+BATCH],map(json.loads,file.read_bytes().splitlines())):
                for b,v in zip(initial(g),r['cases']):
                    verify_pair(v,b,trials[name(g,b)])
            z.write(file,file.name)
        z.writestr('source.sha256',hashlib.sha256(ARCHIVE.read_bytes()).hexdigest())


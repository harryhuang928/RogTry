"""Rebuild frozen pre-fight states from party240. Never starts a campaign or changes a save."""
import json, zipfile, argparse, subprocess, concurrent.futures, hashlib
from pathlib import Path

ROOT=Path(__file__).resolve().parents[1]
CACHE=ROOT/'.godot'/'four'
FIELDS='act row party grades builds pattern relic_ids enemy order buffs type'.split()
def load_games(file):
    with zipfile.ZipFile(file) as z:
        rows=[]
        for i in range(60):
            stem=f'party240-{i:02}'
            lines=z.read(stem+'.jsonl').splitlines()
            if len(lines)!=5 or z.read(stem+'.err').strip(): raise ValueError(stem)
            rows.extend(json.loads(line) for line in lines[1:])
    if [r['seed'] for r in rows]!=list(range(5000,5240)) or any(r['policy']!='selective' or r['max_hearts']!=3 for r in rows):
        raise ValueError('Expected original 240 unique selective games')
    return rows

def initial(r):
    return [f for f in r['fights'] if f['attempt']==1]

def name(r,b):
    return '%d-%d-%02d'%(r['seed'],b['act'],b['row'])

def before(r,b):
    return dict({k:b[k] for k in FIELDS},key=name(r,b))

def prepare(file):
    games=load_games(file)
    CACHE.mkdir(parents=True,exist_ok=True)
    refs={str(a):[before(r,b) for r in games for b in initial(r) if b['act']==a and b['type']=='boss'][:3] for a in (1,2,3)}
    for i in range(24):
        with (CACHE/f'in{i}.jsonl').open('w',encoding='utf8') as f:
            print(json.dumps(refs,ensure_ascii=False),file=f)
            for r in games[i*10:i*10+10]:
                for b in initial(r):
                    # Preserve the full 64-bit seed for reproduction ONLY. It is never a predictor.
                    x=before(r,b)
                    x['check_seed']=str(b['roll'])
                    print(json.dumps(x,ensure_ascii=False),file=f)
    (CACHE/'input.sha256').write_text(hashlib.sha256(file.read_bytes()).hexdigest())

def run(idx,opt):
    tag='check' if opt.check else 'model'
    stem=CACHE/(tag+str(idx))
    with stem.with_suffix('.out').open('wb') as out, stem.with_suffix('.err').open('wb') as err:
        code=subprocess.run([opt.godot,'--headless','--single-threaded-scene','--log-file',str(stem.with_suffix('.log')),
            '--path',str(ROOT),'--script','res://tests/four_replay.gd','--',str(idx),tag],stdout=out,stderr=err,timeout=900).returncode
    errors=stem.with_suffix('.err').read_text(encoding='utf8')
    results=[json.loads(l) for l in stem.with_suffix('.jsonl').read_text(encoding='utf8').splitlines()]
    games=load_games(opt.input)[idx*10:idx*10+10]
    expected=[(name(r,b),int(b['outcome']=='victory'),b['actions']) for r in games for b in initial(r)]
    actual=[(row['key'],*row['audit']) for row in results]
    if code or errors.strip() or actual!=expected:
        mismatches=[(x,y) for x,y in zip(actual,expected) if x!=y]
        raise ValueError((idx,code,errors[:550],len(actual),len(expected),len(mismatches),mismatches[:4]))
    print('OK',idx,len(results),flush=True)

if __name__=='__main__':
    parser=argparse.ArgumentParser()
    parser.add_argument('--input',type=Path,required=True)
    parser.add_argument('--godot',default='godot')
    parser.add_argument('--workers',type=int,default=5)
    parser.add_argument('--start',type=int,default=0)
    parser.add_argument('--end',type=int,default=24)
    parser.add_argument('--check',action='store_true')
    args=parser.parse_args()
    prepare(args.input)
    with concurrent.futures.ThreadPoolExecutor(max_workers=args.workers) as pool:
        jobs=[pool.submit(run,i,args) for i in range(args.start,args.end)]
        for job in concurrent.futures.as_completed(jobs):job.result()


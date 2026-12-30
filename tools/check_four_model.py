"""Read-only verification of the published offline report against both source archives."""
import csv,json,argparse
from pathlib import Path
import four_model as m
import numpy as np

parser=argparse.ArgumentParser()
parser.add_argument('--old',type=Path,required=True,help='RogTry-selective-240 directory')
parser.add_argument('--output',type=Path,required=True)
parser.add_argument('--cache',type=Path,default=m.CACHE)
opt=parser.parse_args()
old,out=opt.old,opt.output
D=json.JSONDecoder().raw_decode((out/'四部分数值模型.html').read_text(encoding='utf8').split("const D=",1)[1])[0]

games,z=m.read_cache(old/'模拟原始记录.zip',opt.cache)
oldreport=json.JSONDecoder().raw_decode((old/'换人换位实测.html').read_text(encoding='utf8').split("const D=",1)[1])[0]
rows,prior,ends=m.design(games,z)
assert len(rows)==6487 and sum(len(r['fights']) for r in games)==6654 and len(games)==240 and len(z)==6487
assert all(abs(a['error']-b['error'])<1e-10 for a,b in zip(prior,oldreport['tests']))
assert len(D['cases'])==len(oldreport['cases'])==650
for a,b in zip(D['cases'],oldreport['cases']):
 assert a['key']==str(b['seed'])+'-%d-16'%b['a'] and a['results']==b['results'] and abs(a['old']-b['pred'][3])<1e-8
def read(filename):
 with (out/(filename+'.csv')).open(encoding='utf-8-sig',newline='') as f:
  rr=list(csv.DictReader(f))
  assert all(None not in r and None not in r.values() for r in rr)
  return rr
forecasts=read('首战预测')
assert len(forecasts)==6487 and len(read('首领同场对照'))==650
assert len(read('验证结果'))==sum(len(s['stats']) for s in D['validation'])
for r,f in zip(rows,forecasts):
 assert (int(f['开局']),int(f['幕']),int(f['站']),int(f['首战获胜']))==(r['seed'],r['a'],r['d'],r['win'])
 assert int(f['验证组'])==r['seed']%5+1 and int(f['独立试打胜场'])==r['trialWins']
for s in D['validation']:
 label=s['label']
 g=[(r,f) for r,f in zip(rows,forecasts) if label=='全部首战' or label==r['kind']+'战' or r['kind']=='首领' and label in ('全部首领','第'+'一二三'[r['a']-1]+'幕首领')]
 for k in m.ORDER:
  ss=s['stats'][k]
  y=np.array([r['win'] for r,f in g])
  p=np.array([float(f[k]) for r,f in g])
  assert np.isfinite(p).all() and np.all((0<=p)&(p<=1))
  assert len(g)==ss['n'] and int(sum((p>=.5)!=y))==ss['wrong']==ss['alarm']+ss['miss']
  assert int(sum((p<.5)&(y==0)))==ss['found']
  assert abs(np.mean((p-y)**2)-ss['error'])<1.e-10
  if ss['auc']!=None:
   diff=p[y==1][:,None]-p[y==0][None,:]
   assert abs(((diff>0)+.5*(diff==0)).mean()-ss['auc'])<1e-10
  if 'extra' in ss:
   assert abs(np.mean([(float(f[k])-v)**2 for r,f in g for v in r['rolls'][1:]])-ss['extra'])<1.e-10
for a in D['acts']:
 ids=[r['key'] for r in rows if r['a']==a['act'] and r['kind']=='首领']
 for i,method in enumerate(['grades','gear','marks','relics','earlier'] if a['act']>1 else ['grades','gear','marks','relics']):
  results=a['changes'][i];b=sum(sum(z[k]['trials'][:4]) for k in ids)
  c=sum(sum(z[k]['earlier'] if method=='earlier' else z[k]['without'][method]) for k in ids)
  assert (results['original'],results['modified'])==(b,c) and b-c==results['gain']-results['harm']
 for foe,x in a['enemy'].items():
  ss=[r['key'] for r in rows if r['name']==foe and r['kind']=='首领' and r['a']==a['act']]
  assert [sum(sum(z[k]['reference'][j]) for k in ss) for j in range(3)]==x['reference']
print('cohort, all outcomes, old model, all validation rows and growth/reference pairs match')
# Flip all held-out labels in a fold, including archived reroll targets. Its forecasts must remain identical.
X,labels=m.encode(rows)
y=np.array([r.get('rate',r['win']) for r in rows])
for fold in range(5):
 test=np.array([r['seed']%5==fold for r in rows])
 assert len({r['seed'] for r,t in zip(rows,test) if t})==48
 edited=y.copy();edited[test]=1-edited[test]
 for j in [5,6]:
  preds,_=m.fit_one(X,labels,edited,~test,j)
  assert np.allclose(preds[test],[float(f[m.ORDER[j-1]]) for f,t in zip(forecasts,test) if t],rtol=0,atol=1e-10)
model=json.loads((out/'模型参数.json').read_text(encoding='utf8'))
for j in [5,6]:
 expected,_=m.fit_one(X,labels,y,np.ones(len(y),bool),j)
 rebuilt=[]
 for game in games:
  prev=None
  for b in m.initial(game):
   state=m.before(game,b);q=z[state['key']]
   rebuilt.append(m.forecast(model,state,q['ally'],q['foe'],prev,q['trials'] if j==6 else None))
   prev=state
 assert np.max(np.abs(np.array(rebuilt)-expected))<1e-9
print('all 5 held-out label flip checks passed. Serialized parameters match on every lineup')
print('extra simulations',sum(len(x['trials']) for x in z.values()),sum(6+16+len(x.get('earlier',[])) for x in z.values() if 'reference' in x))


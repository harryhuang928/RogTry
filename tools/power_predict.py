"""Score a party, an enemy or both without supplying outcomes or campaign progress."""
import argparse,json,subprocess,secrets
from pathlib import Path
from independent_power import p_info,e_info,display,rate_player,rate_enemy,matchup_row,context_row,linear,sig
from power_match import correction
from power_data import check,ROOT,WORK,OUT,write,read,player,enemy

def score(model,party=None,opponent=None):
    """Each optional argument is a (raw side, isolated Godot unit profiles) pair."""
    result={}
    if party is not None:
        own=p_info(*party)
        a=rate_player(model,own)
        result['player']=display(a)
    if opponent is not None:
        foe=e_info(*opponent)
        b=rate_enemy(model,foe)
        result['enemy']=display(b)
    if party is not None and opponent is not None:
        vector=matchup_row(own,foe,a-b,opponent[0])
        head=model['probability']['full']
        adjustment=correction(model['probability']['trees'],context_row(own,foe,vector,opponent[0]))
        result['winProbability']=float(sig(linear(head,vector)+adjustment))
        result['gapOnlyProbability']=float(sig(linear(model['probability']['gap'],vector)))
    return result

def predict(data,model,godot):
    # Only whitelisted configuration fields reach Godot. No combat engine rolls.
    if 'player' not in data and 'enemy' not in data:raise ValueError('provide player and/or enemy')
    rows=[]
    if 'player' in data:rows.append(dict(key='player',p=player(data['player'])))
    if 'enemy' in data:rows.append(dict(key='enemy',e=enemy(data['enemy'])))
    WORK.mkdir(parents=True,exist_ok=True)
    tag=str(secrets.randbelow(900000000)+100000000)
    source=WORK/f'profiles{tag}.jsonl'
    dest=WORK/f'stats{tag}.jsonl'
    logfile=WORK/f'predict{tag}.log'
    try:
        write(source,rows)
        call=subprocess.run([godot,'--headless','--single-threaded-scene','--log-file',str(logfile),
            '--path',str(ROOT),'--script','res://tests/power_profiles.gd','--',tag],capture_output=True,timeout=60)
        check(call.returncode==0 and not call.stderr.strip(),call.stderr.decode(errors='replace')[:500])
        stats={v['key']:v['units'] for v in read(dest)}
        check(set(stats)=={r['key'] for r in rows},'missing units')
        return score(model,(player(data['player']),stats['player']) if 'player' in data else None,
                     (enemy(data['enemy']),stats['enemy']) if 'enemy' in data else None)
    finally:
        for f in [source,dest,logfile]:f.unlink(missing_ok=True)

if __name__=='__main__':
    parser=argparse.ArgumentParser()
    parser.add_argument('input',type=Path)
    parser.add_argument('--model',type=Path,default=OUT/'独立战力模型.json')
    parser.add_argument('--godot',default='godot')
    args=parser.parse_args()
    print(json.dumps(predict(json.loads(args.input.read_text(encoding='utf-8-sig')),json.loads(args.model.read_bytes()),args.godot),
                     ensure_ascii=False,indent=2))


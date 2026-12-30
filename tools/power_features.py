"""Pre-battle covariates only. The two rating functions never see one another."""
from collections import Counter
from math import log1p,log
from statistics import mean

OPENERS={'war_banner','counter_bastion','soul_lantern'}
CONTROL={'stun','ultimate_seal','spirit_seal'}
def hits(skill):
    return min(5,skill.get('count',1) or 5) if skill.get('damage') else 0

def force(skill):
    if not hits(skill):return 0.
    secondary=skill['secondary']
    extra=1 if secondary<0 else secondary/max(.01,skill['multiplier'])
    return skill['power']*(1+extra*(hits(skill)-1))

def characterize(units,relics=(),buffs=()):
    # Local slot order is also the turn order in the current formation definitions.
    flags=set(relics)
    team={}
    taken=False
    entry=Counter()
    for pos,u in units.items():
        for bind in u['bindings']:
            if bind['trigger']!='entry' or bind['kind']!='morale' or bind['condition']:continue
            if bind['target']=='front':targets=[int(pos)-3]
            elif bind['target']=='self':targets=[int(pos)]
            elif bind['target']=='ally' and bind['count']==0:targets=list(map(int,units))
            else:continue
            for target in targets:entry[target]+=bind['parameters']['amount']
    for slot in sorted(map(int,units)):
        u=units[str(slot)]
        a,b=u['basic'],u['ultimate']
        morale=u['initial_morale']+entry[slot]+15*('war_banner' in flags)+25*('initiative' in buffs)
        if 'cleave_mark' in flags and not taken and a['count']==1 and hits(b)>1:
            morale+=25
            taken=True
        ready=min(u['morale_capacity'],morale)>=u['ultimate_threshold']
        first=b if ready else a
        rate=max(.05,u['hit_rate'])*(1+.5*u['critical_rate'])
        normal,ultimate=force(a)*rate,force(b)*rate
        effects=set(u['effects'])
        medium=u['spirit_threshold']>0
        team[slot]=dict(lane=(slot-1)%3,hp=u['entry_hp'],armor=u['def'],res=u['res'],speed=u['speed'],
            power=normal+ultimate,burst=force(first)*rate,primary=first['power'],magic=first['magic'],
            normal=normal,ultimate=ultimate,ratio=(a['magic']*normal+b['magic']*ultimate)/max(1,normal+ultimate),
            ready=int(ready),morale=min(1,morale/u['ultimate_threshold']),
            block=u['block_rate'],evade=u['evasion_rate'],pierce=u['break_rate'],crit=u['critical_rate'],
            resist=u['anti_critical_rate'],hit=u['hit_rate'],medium=medium,spirit=force(u['spirit_ultimate']),
            effects=effects,cc=int(bool(CONTROL&effects)),extra=int(bool('extra' in effects or a['extra'] or b['extra'])),
            ward=int(bool(effects&{'ward','shared_ward'}) or ('counter_bastion' in flags and len(team)<2)),
            # Transformed attacks can trigger the on-hit relic, never its entry morale.
            spirit_aoe=max(hits(u['spirit_basic']),hits(u['spirit_ultimate'])) if medium else 0,
            formation_help=int(a['target']=='front' or b['target']=='front' or a['extra']==2 or b['extra']==2 or any(
                v['target']=='front' for v in u['bindings'])),aoe=max(hits(a),hits(b)),opening_count=hits(first))
    return team

def eligible(team,relics=()):
    us=list(team.values())
    def any1(k):return any(u[k] for u in us)
    return {'crit_sigil':any1('crit'),'cleave_mark':any(max(u['aoe'],u['spirit_aoe'])>1 for u in us),
            'binding_seal':any1('cc'),'followthrough_badge':any1('extra') or any1('medium') or 'echo_hourglass' in relics,
            'guard_clasp':any1('block'),'ward_pact':any1('ward') or 'reserve_ward' in relics,'spirit_chime':any1('medium'),
            'soul_lantern':any1('medium')}

def ordered(team):
    lanes=[[] for _ in range(3)]
    for pos in sorted(team): lanes[team[pos]['lane']].append(team[pos])
    return lanes

def side_features(team):
    units=list(team.values())
    def total(key):return sum(u[key] for u in units)
    d={'people':len(units)}
    for k in ('hp','normal','ultimate','armor','res','burst','speed','primary','spirit'):
        d[k]=log1p(total(k)/1000.)
    for k in ('hit','crit','evade','block','pierce','resist','ward','medium','morale','ready','cc','extra','aoe','opening_count'):
        d[k]=total(k)
    for effect in set().union(*(u['effects'] for u in units)):
        d['fx:'+effect]=sum(effect in u['effects'] for u in units)
    lanes=ordered(team)
    cover=[lane[0] for lane in lanes if lane]
    lead=max(units,key=lambda u:u['power'])
    d.update(magic=sum(u['power']*u['ratio'] for u in units)/max(1,total('power')),
             carry=log1p(lead['power']/1000.),peak_hp=log1p(max(u['hp'] for u in units)/1000.),
             lanes=len(cover),line_hp=sum(u['hp'] for u in cover)/max(1,total('hp')),
             fragile=min(u['hp'] for u in cover)/10000.,blocked=sum(u['ward'] for u in cover),
             core_safe=int(all(u is not lead for u in cover)),core_turn=next(j for j,u in enumerate(units) if u is lead),
             first_two=sum(u['burst'] for u in units[:2])/max(1,total('burst')),
             protected=sum(u['power'] for lane in lanes for u in lane[1:])/max(1,total('power')),
             link=sum(u['formation_help'] and slot-3 in team for slot,u in team.items()),
             link_damage=sum(team[s-3]['power'] for s,u in team.items() if u['formation_help'] and s-3 in team)/max(1,total('power')))
    return d

def player_features(p,units):
    # Chest relics have a separate paired estimate. Omit them from all
    # standalone channels here so that their contribution is counted once.
    openers=OPENERS.intersection(p['relic_ids'])
    team=characterize(units,openers)
    d=side_features(team)
    for slot,idx in p['party'].items():
        k=str(idx)
        b=p['builds'][k]
        d['role:'+k]=1.
        d['path:'+k+b['route']]=1.
        for it in b['items']:d['item:'+it]=d.get('item:'+it,0)+1
        for mark in b['marks'].values():d['mark:'+mark]=d.get('mark:'+mark,0)+1
    for rel in openers:
        if eligible(team).get(rel,True):d['opening:'+rel]=1
    d['promotion']=sum(min(2,x) for x in p['grades'].values())
    d['items']=sum(len(b['items']) for b in p['builds'].values())
    d['marks']=sum(len(b['marks']) for b in p['builds'].values())
    d['formation:'+p['pattern']]=1.
    return d

def enemy_features(e,units):
    team=characterize(units,buffs=e['buffs'])
    d=side_features(team)
    order=e['order']
    d['squad:'+e['enemy']]=1.
    for k in ('attack','cover','guard'):d['order_'+k]=float(order.get(k,0))
    if order:
        lead=team[order['slot']]
        d['order:'+order['kind']]=1.
        d['leader_hp']=log1p(lead['hp']/1000.)
        d['leader_power']=lead['power']/10000.
        d['leader_lane:'+str(lead['lane'])]=1.
    # Encounter HP already includes vitality and the commander's modifier.
    for k in e['buffs']:d['buff:'+k]=1.
    return d

def matchup(own,opposition,e):
    # Only the probability layer is allowed to see both sides.
    p=ordered(own)
    q=ordered(opposition)
    order=e['order']
    u=list(own.values())
    foe=list(opposition.values())
    def amount(us,k):return sum(x[k] for x in us)
    def strength(us):return amount(us,'power')
    def share(us,k):return amount(us,k)/max(1,amount(u,k))
    guards=lambda t:sum(1 for x in t if 'control_guard' in x['effects'] or 'cleanse' in x['effects'])
    counter=lambda effect:sum(effect in x['effects'] for x in u)
    def ratio(t):return sum(x['power']*x['ratio'] for x in t)/max(1,strength(t))
    magic=ratio(u)
    d={'initiative':int(amount(u,'speed')>amount(foe,'speed')),
       'first_hit':min(3,amount(u,'burst')/amount(foe,'hp')),
       'first_risk':min(3,amount(foe,'burst')/amount(u,'hp')),
       'foe_control_unguarded':amount(foe,'cc')/(1+guards(u)),
       'ally_control_unguarded':amount(u,'cc')/(1+guards(foe)),
       'denied_healing':counter('healing_block')*(int('triage' in e['buffs'])+sum('heal' in x['effects'] for x in foe)),
       'magic_into_armor':magic*amount(foe,'res')/max(1,amount(foe,'armor')+amount(foe,'res')),
       'rival_hits':ratio(foe)*amount(u,'res')/max(1,amount(u,'armor')+amount(u,'res'))}
    d['immune_pierce']=counter('immunity_pierce')*amount(foe,'ward')
    hazards=[]
    for a,b in zip(p,q):
        if not (a and b):continue
        hazards.append(strength(b)/max(a[0]['hp'],1))
    d['front_risk']=max(hazards,default=0)
    d['exposed_lanes']=sum(int(bool(b) and not a) for a,b in zip(p,q))
    d['counter_damage']=int('damage' in e['buffs'])*amount(foe,'burst')/amount(u,'hp')
    if order:
        leader=opposition[order['slot']]
        lane=leader['lane']
        aligned=p[lane]
        kind=order['kind']
        front=aligned[0] if aligned else {}
        leader_hp=leader['hp']
        core=max(u,key=lambda v:v['power'])
        on_lane=int(core['lane']==lane)
        blocked=(1-magic) if kind=='iron' else magic if kind=='mirror' else 0
        direct=sum(t['primary'] for t in aligned)
        multi=sum(t['opening_count']>1 for t in u)
        d.update(counter_core=on_lane, exposed_core=int(front is core),
                 leader_pressure=strength(aligned)/leader_hp,leader_opener=direct/leader_hp,
                 order_share=share(aligned,'power'),empty_order=int(not aligned),
                 pressure_under_cover=order['cover']*share(aligned,'power'),
                 strong_guard=order['guard']*on_lane,blocked=blocked,
                 armored_attack=blocked*share(aligned,'power'),warded=front.get('ward',0)*int(order['guard']),
                 front_safety=front.get('hp',0)/max(1,strength(q[lane])),
                 counter_stun=sum(x['cc'] for x in aligned),cc_area=multi*amount(u,'cc'),
                 front_control=guards(aligned),unsafe_drum=int(kind=='drum' and front is core),
                 pierce_ward=int(kind=='ward')*counter('immunity_pierce'),
                 seal_triage=int(kind=='triage')*counter('healing_block'),
                 drum_protect=int(kind=='drum')*guards(u),
                 mirror_erode=int(kind=='mirror')*counter('magic_down'),
                 break_armor=int(kind=='iron')*counter('armor_down'))
        for fx,threat in [('magic_down','mirror'),('armor_down','iron'),('immunity_pierce','ward'),
                          ('healing_block','triage'),('control_guard','drum')]:
            d['aligned:'+fx]=int(kind==threat)*sum(fx in x['effects'] for x in aligned)
        d['lane_bonus:'+kind]=share(aligned,'power')
        d['leader_burst:'+kind]=direct/leader_hp
    return d


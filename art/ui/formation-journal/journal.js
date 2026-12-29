'use strict';
const $ = selector => document.querySelector(selector);
const $$ = selector => [...document.querySelectorAll(selector)];
const stage = $('#journal');
let zoom;
function fit(){
  zoom = Math.min(innerWidth/1280, innerHeight/720);
  stage.style.setProperty('--zoom', zoom);
}
fit();
addEventListener('resize', fit);

// Mirrors FormationDefinition.PATTERNS, including front-to-back action order.
const slots = [7,4,1,8,5,2,9,6,3];
const patterns = {
  十字阵:[2,4,5,6,8], 阶梯阵:[1,4,5,8,9], 燕尾阵:[1,3,4,6,8],
  丁字阵:[1,2,3,5,8], 右弧阵:[2,3,4,6,7], 锋矢阵:[2,4,6,7,9],
  梅花阵:[1,3,5,7,9], 斜桥阵:[1,4,5,6,9], 人字阵:[3,4,5,7,9], 左弧阵:[3,4,6,7,8]
};
const party = [
  ['守卫','守卫','C'],['疾剑士','剑士','B'],['星陨大法师','法师','S'],
  ['冲锋统领','战旗手','S'],['追风游侠','游侠','B']
];
const tiers = {
  C:['#457969','#bcd5b6',1], B:['#62559b','#ccc2e6',2],
  A:['#ae4261','#f3b8bb',3], S:['#b36918','#ffda82',4]
};
const equipment = {
  C01:['磨刃短剑','普通','物攻 +3000','#79ac85'],
  R07:['猎王瞄镜','稀有','物攻 +3600　暴击 +8%　命中 +2%','#9483ff'],
  E01:['破军刃','史诗','物攻 +6000　暴击 +10%　破击 +6%','#ee5385']
};
let current='十字阵', field={2:0,4:1,5:2,6:3,8:4}, onlyFree=false;
const gear=party.map((_,i)=>i===3?Object.keys(equipment):[null,null,null]);
gear.push(Array(7).fill(null));
const bag=gear.length-1;
const home=id=>Number(Object.keys(field).find(slot=>field[slot]===id)||0);
const sprite=id=>'<i aria-hidden="true" class="sprite s'+id+'"><img src="company.png" draggable="false" alt=""></i>';
const tip=$('#tip'), overlay=$('#overlay'), ghost=$('#ghost');
const hint=$('#hint span'), defaultHint=hint.textContent;
let picked='', placing=null, down=null, dragging=false, timer, lastFocus;
const use=(name)=>'<svg aria-hidden="true"><use href="#'+name+'"/></svg>';
function say(message){
  clearTimeout(timer);
  hint.textContent=message||defaultHint;
  if(!picked && placing===null) timer=setTimeout(()=>hint.textContent=defaultHint,3000);
}

function plate(tier,small){
  const [ink,wash,stars]=tiers[tier];
  const outline=small?'M5 6L114 5L116 139L5 140Z':'M6 38Q8 7 60 7Q112 7 114 38L114 134L106 141H14L6 134Z';
  const inside=small?'M10 11L109 10L111 135L10 135Z':'M11 39Q14 13 60 13Q106 13 109 39V132L104 136H16L11 132Z';
  const starsArt=Array.from({length:stars},(_,i)=>'<path transform="translate('+(60+(i-(stars-1)/2)*11)+' 12)" d="M0-5L1.5-1.8L5-1.5L2.3 1L3 4.6L0 2.7L-3 4.6L-2.3 1L-5-1.5L-1.5-1.8Z" fill="#fff2be"/>').join('');
  const size=stars*6+6;
  const leaves=tier==='S'?[1,-1].map(dir=>'<g transform="translate('+(dir<0?120:0)+' 0) scale('+dir+' 1)" fill="#f2b030" stroke="#7e4113" stroke-width="1.2"><path d="M7 80Q0 64 7 48Q12 61 7 70Q11 58 18 57Q18 66 9 72Q14 69 17 73L10 79Z"/><path d="M6 52L2 45L7 36L12 46Z" fill="#ffde79"/></g>').join(''):'';
  return `<svg class="plate" viewBox="0 0 120 145" preserveAspectRatio="none">
    <g stroke-linejoin="round" filter="url(#rough)">
      <path d="${outline}" fill="#fff3d4" stroke="#4d341e" stroke-width="2.2"/>
      <path d="${inside}" fill="${wash}" stroke="${ink}" stroke-width="3.2"/>
      <path d="${inside}" fill="url(#dots)"/>
      <path d="M12 100H109V132L104 135H16L12 132Z" fill="#ffefcc"/>
      <path d="M12 84Q4 29 60 22Q116 27 108 85" fill="none" stroke="#fffbe1" stroke-width="1.6" opacity=".9"/>
    </g>${leaves}</svg><svg class="rank" viewBox="0 0 120 145" preserveAspectRatio="none">
     <path d="M${60-size} 2H${60+size}L${57+size} 18L60 20L${63-size} 18Z" fill="${ink}" stroke="#563413" stroke-width="1.1"/>
     ${starsArt}</svg>`;
}
function item(owner,index){
  const key=owner+'-'+index, code=gear[owner][index], data=equipment[code];
  const label=data?data[0]:owner===bag?'备战空格，可卸下装备':'装备槽 '+(index+1);
  return `<button data-key="${key}" class="item ${data?'filled':''} ${picked===key?'picked':''}" aria-label="${label}" style="--rim:${data?.[3]||'transparent'}">${data?'<img draggable="false" src="../paper/item_'+code+'.png" alt="">':''}</button>`;
}
function card(id,small=false){
  const [name,,tier]=party[id], pos=home(id);
  const marker=small?(pos?use('tick'):''):patterns[current].indexOf(pos)+1;
  return `<div class="card" data-id="${id}">
    <button class="art" draggable="false" aria-label="${name}，${pos?'已上阵，第'+(patterns[current].indexOf(pos)+1)+'个出手':'未上阵'}">
      ${plate(tier,small)}${sprite(id)}
      <svg class="strip" viewBox="0 0 120 27" preserveAspectRatio="none"><path d="M2 2Q58 4 118 2L115 13L118 24Q67 22 2 25L5 14Z" fill="#fff1cc" stroke="#6c4522" stroke-width="1.4" filter="url(#rough)"/></svg>
      <span class="name">${name}</span>${marker?'<span class="mark">'+marker+'</span>':''}
    </button><div class="gear">${gear[id].map((_,i)=>item(id,i)).join('')}</div></div>`;
}
function compass(index){
  const sketch=['M25 67L40 48L46 55L58 37L78 67M51 48L58 51L63 46M34 57L41 60L44 54','M27 62Q36 58 45 62T63 62T78 62M32 68Q42 64 49 68T68 68M49 54V34L35 53H67L55 40','M24 67Q41 63 73 68M42 65V36L31 52H36L26 61H51L45 53H50L42 36M59 66V28L50 43H55L48 53H53L47 61H73L66 51H69L63 43H67L59 28','M27 65H75M32 65L51 37L69 65M44 65L51 52L58 65M51 37V27L66 31L51 34'][index%4];
  return `<div class="closed" aria-label="封闭阵位"><svg viewBox="0 0 100 100"><g stroke="currentColor" fill="none" filter="url(#rough)">
   <circle cx="50" cy="50" r="43" stroke-dasharray="4 5"/><circle cx="50" cy="50" r="37" stroke-width="1.2"/>
   <path d="${sketch}" stroke-linecap="round" stroke-linejoin="round" stroke-width="1.9"/>
   <path d="M47 7L50 2L53 7L50 12ZM47 93L50 88L53 93L50 98Z" fill="currentColor"/></g></svg></div>`;
}
function drawMap(){
  const points=slots.map((_,i)=>[64+137*(i%3),73+153*Math.floor(i/3)]);
  let lines='';
  for(let i=0;i<9;i++)for(const d of [1,3]){
    if(i+d>=9 || (d===1 && i%3===2))continue;
    const [x,y]=points[i],[a,b]=points[i+d];
    lines+='<path d="M'+x+' '+y+'L'+a+' '+b+'"/>';
  }
  $('#map').innerHTML=`<svg viewBox="0 0 402 452"><g fill="none" stroke="#ad8153" stroke-width="1.5" stroke-dasharray="4 7" opacity=".62" filter="url(#rough)">${lines}</g></svg>`;
}
function render(){
  tip.hidden=true;
  $('#current').textContent=current;
  $('#total').textContent=Object.keys(field).length+' / 5';
  $('nav').innerHTML=Object.entries(patterns).map(([name,list])=>
    `<button data-pattern="${name}" aria-pressed="${name===current}"><span class="mini">${slots.map(s=>'<i class="'+(list.includes(s)?'on':'')+'"></i>').join('')}</span>${name}</button>`).join('');
  let closed=0;
  $('#board').innerHTML=slots.map(slot=>{
    const n=patterns[current].indexOf(slot)+1;
    const cell=!n?compass(closed++):field[slot]!=null?card(field[slot]):`<button class="available"><span class="mark">${n}</span><strong>+</strong>拖入角色</button>`;
    return `<div class="cell" data-slot="${slot}" data-open="${!!n}">${cell}</div>`;
  }).join('');
  $('#bag').innerHTML=gear[bag].map((_,i)=>item(bag,i)).join('');
  filterRoster();
}
function filterRoster(){
  const query=$('#search').value.trim();
  const visible=party.map(([name,role],i)=>(name+role+(i?'输出':'坦克')).includes(query)&&(!onlyFree||!home(i))?card(i,true):'');
  $('#roster').innerHTML=visible.join('');
  $('#empty').hidden=visible.some(Boolean);
  $('#empty').textContent=query?'未找到匹配的角色': '全员已上阵';
  $$('#filter button').forEach((b,i)=>b.setAttribute('aria-pressed',String(onlyFree===!!i)));
}
function put(id,slot){
  if(!patterns[current].includes(slot))return say('该阵位未开放');
  const old=home(id), other=field[slot];
  if(old)delete field[old];
  if(old && other!=null)field[old]=other;
  field[slot]=id;
  placing=null;
  render();
  say(old&&other!=null&&old!==slot?'已交换站位':party[id][0]+' 已上阵');
}
function remove(id){
  delete field[home(id)];
  placing=null;
  render();say(party[id][0]+' 已下阵，装备保留');
}
function at(key){
  const [o,i]=key.split('-');
  return gear[o][i];
}
function transfer(from,to){
  const [o,i]=from.split('-').map(Number),[a,b]=to.split('-').map(Number);
  const code=gear[o][i];
  if(!code)return;
  if(a===bag && gear[a][b])return transfer(from,bag+'-'+gear[bag].indexOf(null));
  picked='';
  if(a!==bag && gear[a][b] && from!==to){
    const free=gear[bag].indexOf(null);
    gear[bag][free]=gear[a][b];
  }
  if(from!==to){
    gear[o][i]=null;
    gear[a][b]=code;
  }
  render();
  say(from===to?defaultHint:a===bag?'已卸下 '+equipment[code][0]:party[a][0]+' 已装备 '+equipment[code][0]);
}
function inspect(id){
  const [name,job,tier]=party[id],slot=home(id);
  const list=gear[id].filter(Boolean).map(code=>equipment[code][0]);
  show(name,job+'　·　'+tier+' 级　·　'+(slot?'第 '+(patterns[current].indexOf(slot)+1)+' 个出手':'未上阵')+'\n已装备 '+list.length+' / 3\n'+(list.join('　')||'暂无装备'),id);
}
function show(title,body,id){
  lastFocus=document.activeElement;tip.hidden=true;
  $('article').innerHTML=(id==null?'':sprite(id))+'<h2 id="dialogTitle">'+title+'</h2><p>'+body+'</p><button id="close">返回布阵</button>'+
    (id==null?'':(home(id)?'<button id="remove">下阵</button>':'')+'<button id="place">'+(home(id)?'调整站位':'上阵')+'</button>');
  overlay.hidden=false;
  $('#close').onclick=closePanel;
  if($('#remove'))$('#remove').onclick=()=>{closePanel();remove(id)};
  if($('#place'))$('#place').onclick=()=>{closePanel();placing=id;say('请选择 '+party[id][0]+' 的阵位，按 Esc 取消')};
  $('#close').focus({preventScroll:true});
}
function closePanel(){
  overlay.hidden=true;
  if(lastFocus?.isConnected)lastFocus.focus({preventScroll:true});
}
overlay.onclick=e=>{if(e.target===overlay)closePanel()};
const skills={"守卫":{"body":"普攻    敌方单体  ·  50% 双攻较高值\n大招    敌方单体  ·  100% 双攻较高值\n入场    双攻较高的一项 +10%（相同时取物攻）","brief":"普攻    敌方单体  ·  50% 双攻较高值\n大招    敌方单体  ·  100% 双攻较高值"},"疾剑士":{"body":"普攻    敌方单体  ·  65% 物攻\n大招    敌方单体  ·  100% 双攻较高值\n出手后，本次击杀敌人，自身额外出手 1 次\n    每大回合最多 1 次\n入场    双攻较高的一项 +10%（相同时取物攻）","brief":"普攻    敌方单体  ·  65% 物攻\n大招    敌方单体  ·  100% 双攻较高值\n出手后，本次击杀敌人，自身额外出手 1 次\n    每大回合最多 1 次"},"星陨大法师":{"body":"普攻    敌方单体  ·  60% 魔攻\n大招    敌方全体  ·  100% 魔攻\n被动    本次攻击，只攻击1人，自身倍率加值 25%\n入场    双攻较高的一项 +10%（相同时取物攻）","brief":"普攻    敌方单体  ·  60% 魔攻\n大招    敌方全体  ·  100% 魔攻\n被动    本次攻击，只攻击1人，自身倍率加值 25%"},"冲锋统领":{"body":"普攻    敌方单体  ·  50% 双攻较高值\n大招\n出手后，正前方队友回气 35，蓄势 15%\n出手后，正前方队友额外出手 1 次\n    每大回合最多 1 次\n被动    入场，正前方队友回气 25\n入场    双攻较高的一项 +10%（相同时取物攻）","brief":"普攻    敌方单体  ·  50% 双攻较高值\n大招\n出手后，正前方队友回气 35，蓄势 15%\n出手后，正前方队友额外出手 1 次\n    每大回合最多 1 次\n被动    入场，正前方队友回气 25"},"追风游侠":{"body":"普攻    敌方单体  ·  50% 双攻较高值\n大招 · 疾行\n出手后，自身额外出手 1 次，本次增伤 20%\n入场    双攻较高的一项 +10%（相同时取物攻）","brief":"普攻    敌方单体  ·  50% 双攻较高值\n大招 · 疾行\n出手后，自身额外出手 1 次，本次增伤 20%"}};
let pinned=null;
function dismiss(){
  clearTimeout(hoverTimer);pinned=null;tip.hidden=true;tip.classList.remove('pinned');
  $('#relic').setAttribute('aria-pressed','false');
}
function pin(el){
  if(pinned===el){dismiss();return}
  dismiss();
  const r=el.getBoundingClientRect();
  hover({target:el,clientX:r.left+r.width/2,clientY:r.bottom},true);
}
$('#relic').onclick=e=>pin(e.currentTarget);
$('#back').onclick=$('#done').onclick=()=>show('出战准备',current+'　·　已上阵 '+Object.keys(field).length+' / 5\n'+patterns[current].map(s=>party[field[s]]?.[0]).filter(Boolean).join('　')+'\n\n此处返回出战准备页。设计预览不写入存档。');
$('#search').oninput=filterRoster;
$('#filter').onclick=e=>{
  const button=e.target.closest('button');
  if(button){onlyFree=button===e.currentTarget.lastElementChild;filterRoster()}
};
$('nav').onclick=e=>{
  const key=e.target.closest('button')?.dataset.pattern;
  if(!key||key===current)return;
  current=key;field={};picked='';placing=null;render();say('已切换为'+key+'，请从备战席拖入角色');
};
drawMap();render();
function position(e){
  const r=stage.getBoundingClientRect();
  return [(e.clientX-r.left)/zoom,(e.clientY-r.top)/zoom];
}
function pointAt(e){
  return document.elementFromPoint(e.clientX,e.clientY);
}
function clearDrag(){
  down=null;dragging=false;ghost.hidden=true;$('#drop').hidden=true;
  stage.classList.remove('drag-active');
  $$('.moving').forEach(el=>el.classList.remove('moving'));
  $('#landing').hidden=true;
  $$('.target').forEach(el=>el.classList.remove('target'));
}
let hoverTimer;
function hover(e,lock=false){
  if(pinned)return;
  clearTimeout(hoverTimer);
  tip.hidden=true;
  const el=e.target.closest('[data-pattern],.art,.item,#relic');
  if(!el||!overlay.hidden||e.pointerType==='touch')return;
  let title='',body='';
  if(el.id==='relic'){
    title='破晓战旗 · 稀有';
    body='每场战斗入场效果结算后，我方全体获得 15 气势，不超过容量。';
  }else if(el.matches('[data-pattern]')){
    title=el.dataset.pattern;
    body=title===current?'当前阵型 · 重复选择保留站位':'切换后全员下阵，装备保留。阵型无属性加成。';
  }else if(el.matches('.item')){
    const data=equipment[at(el.dataset.key)];
    if(!data)return;
    title=data[0]+' · '+data[1];
    body=data[2]+'\n拖动转移 · 点击选择'+(el.closest('#bag')?'':' · 右键卸下');
  }else{
    const id=+el.closest('.card').dataset.id;
    const pos=home(id);
    title=party[id][0]+' · '+party[id][2]+' 级';
    body=(pos?'已上阵 · 第 '+(patterns[current].indexOf(pos)+1)+' 个出手':'未上阵')+'\n'+skills[party[id][0]][lock?'body':'brief']+(lock?'':'\n右键固定说明 · 拖动调整站位');
  }
  const open=()=>{
    if(!el.isConnected||down||!overlay.hidden)return;
    if(lock){pinned=el;tip.classList.add('pinned');$('#relic').setAttribute('aria-pressed',String(el.id==='relic'))}
    tip.innerHTML='<b>'+title+'</b>'+body;
    tip.hidden=false;
    const [x,y]=position(e);
    tip.style.left=(x+tip.offsetWidth>1240?x-tip.offsetWidth-22:x+22)+'px';
    tip.style.top=Math.max(12,Math.min(701-tip.offsetHeight,y+12))+'px';
  };
  if(lock)open();else hoverTimer=setTimeout(open,200);
}
let suppress=0;
stage.addEventListener('pointerdown',e=>{
  if(tip.contains(e.target))return;
  if(pinned!==e.target.closest('.art,#relic')||e.button===0&&!e.target.closest('#relic'))dismiss();
  clearTimeout(hoverTimer);if(!pinned)tip.hidden=true;
  if(e.button!==0||!overlay.hidden)return;
  const el=e.target.closest('.art,.item');
  if(!el)return;
  suppress=0;
  const key=el.dataset.key;
  if(key&&!at(key))return;
  down={key,id:key?null:+el.closest('.card').dataset.id,x:e.clientX,y:e.clientY};
});
addEventListener('pointermove',e=>{
  if(!down){hover(e);return}
  if(!dragging&&Math.hypot(e.clientX-down.x,e.clientY-down.y)<6*zoom)return;
  if(!dragging){
    dragging=true;picked='';placing=null;
    if(!down.key){
      stage.classList.add('drag-active');
      $$('.card[data-id="'+down.id+'"]').forEach(el=>el.classList.add('moving'));
    }
    $$('.picked').forEach(el=>el.classList.remove('picked'));
    ghost.innerHTML=down.key?'<img alt="" src="../paper/item_'+at(down.key)+'.png">':sprite(down.id);
    ghost.hidden=false;
    $('#drop').hidden=!!down.key||!home(down.id);
  }
  const [x,y]=position(e);
  ghost.style.left=x+'px';ghost.style.top=y+'px';
  $$('.target').forEach(el=>el.classList.remove('target'));
  const dest=pointAt(e)?.closest(down.key?'.item':'.cell[data-open="true"],#bench');
  const label=$('#landing');label.hidden=true;
  if(dest && (dest.id!=='bench'||home(down.id))){
    dest.classList.add('target');
    if(!down.key && dest.matches('.cell')){
      const slot=+dest.dataset.slot, occupied=field[slot]!=null;
      label.textContent=field[slot]===down.id?'原位':!occupied?'松开上阵':home(down.id)?'松开换位':'松开替换';
      label.style.left=(dest.offsetLeft+$('#field').offsetLeft+dest.offsetWidth/2)+'px';
      label.style.top=(dest.offsetTop+$('#field').offsetTop+$('#board').offsetTop+dest.offsetHeight-38)+'px';
      label.hidden=false;
    }
  }
});
addEventListener('pointerup',e=>{
  if(!down)return;
  const {key,id}=down,dragged=dragging;
  clearDrag();
  if(!dragged)return;
  suppress=performance.now()+120;
  const hit=pointAt(e);
  if(!hit)return;
  if(key){
    const target=hit.closest('.item')?.dataset.key;
    if(target)transfer(key,target);
    return;
  }
  const slot=hit.closest('.cell')?.dataset.slot;
  if(slot)put(id,+slot);
  else if(hit.closest('#bench')&&home(id))remove(id);
});
addEventListener('pointercancel',clearDrag);
addEventListener('blur',()=>{clearDrag();dismiss()});
document.addEventListener('pointerleave',()=>{if(!pinned)dismiss()});
stage.addEventListener('contextmenu',e=>{
  const target=e.target.closest('.art,#relic');
  if(target){e.preventDefault();pin(target);return}
  const key=e.target.closest('.item')?.dataset.key;
  if(!key)return;
  e.preventDefault();
  if(!key.startsWith(bag+'-')&&at(key))transfer(key,bag+'-'+gear[bag].indexOf(null));
});
stage.addEventListener('click',e=>{
  if(performance.now()<suppress||!overlay.hidden)return;
  const cell=e.target.closest('.cell'), key=e.target.closest('.item')?.dataset.key;
  if(key){
    placing=null;
    if(picked&&picked!==key&&(!key.startsWith(bag+'-')||!at(key)))return transfer(picked,key);
    picked=at(key)&&key!==picked?key:'';
    $$('.item').forEach(el=>el.classList.toggle('picked',el.dataset.key===picked));
    say(picked?'点击装备槽穿戴或替换，点击左侧空格卸下':defaultHint);
  }else if(cell&&placing!==null)put(placing,+cell.dataset.slot);
  else if(e.target.closest('.art'))inspect(+e.target.closest('.card').dataset.id);
  else if(e.target.closest('.available'))say('从备战席拖入角色，或点击头像选择上阵');
});
addEventListener('keydown',e=>{
  if(e.key==='Tab'&&!overlay.hidden){
    const buttons=$$('article button'),idx=buttons.indexOf(document.activeElement);
    e.preventDefault();buttons[(idx+(e.shiftKey?-1:1)+buttons.length)%buttons.length].focus();
  }
  if(e.key!=='Escape')return;
  if(pinned){dismiss();return}
  if(!overlay.hidden){closePanel();return}
  if(down)suppress=performance.now()+200;
  clearDrag();picked='';placing=null;tip.hidden=true;
  $$('.picked').forEach(el=>el.classList.remove('picked'));
  say(defaultHint);
});

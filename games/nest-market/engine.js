/* Original Jjack Club practice game. Pure local rules; no account or currency access. */
(function(global){
'use strict';
const families=[{name:'씨앗',icon:'🌾'},{name:'잎새',icon:'🍃'},{name:'깃털',icon:'🪶'},{name:'나뭇가지',icon:'🪵'},{name:'열매',icon:'🫐'}];
const goals=[
 {name:'알록달록',desc:'서로 다른 문양 3개면 +3점',test:t=>new Set(t.map(x=>x.f)).size===3},
 {name:'작은 보물',desc:'숫자가 모두 4 이하면 +3점',test:t=>t.every(x=>x.n<=4)},
 {name:'딱 열다섯',desc:'숫자 합이 15면 +3점',test:t=>t.reduce((s,x)=>s+x.n,0)===15},
 {name:'짝짝',desc:'같은 숫자가 2개 이상이면 +3점',test:t=>new Set(t.map(x=>x.n)).size<3},
 {name:'큰 수확',desc:'숫자가 모두 5 이상이면 +3점',test:t=>t.every(x=>x.n>=5)},
 {name:'쌍둥이 둥지',desc:'같은 문양이 2개 이상이면 +3점',test:t=>new Set(t.map(x=>x.f)).size<3}
];
function deck(){return families.flatMap((_,f)=>Array.from({length:8},(_,i)=>({id:f+'-'+(i+1),f,n:i+1})))}
function shuffle(a,rng){a=a.slice();for(let i=a.length-1;i>0;i--){const j=Math.floor(rng()*(i+1));[a[i],a[j]]=[a[j],a[i]]}return a}
function combo(t,goal){
 if(t.length!==3 || new Set(t.map(x=>x.id)).size!==3)throw Error('서로 다른 패 3장이 필요합니다.');
 const ns=t.map(x=>x.n).sort((a,b)=>a-b),nf=new Set(t.map(x=>x.f)).size,nn=new Set(ns).size;
 const opts=[{name:'기본 수집',value:0}];
 if(nn===1)opts.push({name:'세쌍둥이',value:9});
 if(nf===1)opts.push({name:'한 종류 둥지',value:6});
 if(ns[0]+1===ns[1]&&ns[1]+1===ns[2])opts.push({name:'숫자 사다리',value:5});
 if(nf===3)opts.push({name:'다채로운 둥지',value:3});
 if(nn===2)opts.push({name:'숫자 짝',value:2});
 const p=opts.sort((a,b)=>b.value-a.value)[0],bonus=goal.test(t)?3:0;
 return {name:p.name,pattern:p.value,bonus,total:3+p.value+bonus};
}
function subsets(a){const out=[];for(let i=0;i<a.length-2;i++)for(let j=i+1;j<a.length-1;j++)for(let k=j+1;k<a.length;k++)out.push([a[i],a[j],a[k]]);return out}
function best(a,goal){return subsets(a).map(tiles=>({tiles,...combo(tiles,goal)})).sort((a,b)=>b.total-a.total)[0]}
function create(count,rng=Math.random){
 if(!Number.isInteger(count)||count<2||count>5)throw Error('2~5인만 가능합니다.');
 const players=Array.from({length:count},(_,i)=>({name:['나','콩이','모찌','토리','밤이'][i],cpu:i>0,total:0,hand:[],chosen:[]}));
 const s={players,round:0,goal:null,goalOrder:shuffle(goals,rng),market:[],events:[],results:[],phase:'ready',rng,turn:0,first:0};
 next(s);return s;
}
function next(s){
 if(s.phase!=='ready'&&s.phase!=='result')return false;
 if(s.round>=6){s.phase='finished';return true}
 s.round++;s.goal=s.goalOrder[s.round-1];s.first=(s.round-1)%s.players.length;s.turn=s.first;s.picks=0;s.events=[];s.results=[];
 const d=shuffle(deck(),s.rng);
 s.players.forEach(p=>{p.hand=d.splice(0,4);p.chosen=[]});
 s.market=d.splice(0,s.players.length+2);s.phase='draft';cpuDraft(s);return true;
}
function draft(s,id){
 if(s.phase!=='draft')return false;
 const i=s.market.findIndex(t=>t.id===id);if(i<0)return false;
 const p=s.players[s.turn],tile=s.market.splice(i,1)[0];p.hand.push(tile);
 s.events.push({name:p.name,tile});s.picks++;
 if(s.picks===s.players.length){s.phase='choose';return true}
 s.turn=(s.turn+1)%s.players.length;return true;
}
function cpuDraft(s){
 while(s.phase==='draft'&&s.players[s.turn].cpu){
  const p=s.players[s.turn];
  const ranked=s.market.map(tile=>({tile,score:best([...p.hand,tile],s.goal).total,tie:s.rng()})).sort((a,b)=>b.score-a.score||b.tie-a.tie);
  draft(s,ranked[0].tile.id);
 }
}
function pick(s,id){if(s.phase!=='draft'||s.turn!==0)return false;if(!draft(s,id))return false;cpuDraft(s);return true}
function submit(s,ids){
 if(s.phase!=='choose'||!Array.isArray(ids)||ids.length!==3||new Set(ids).size!==3)return false;
 const hand=s.players[0].hand,tiles=ids.map(id=>hand.find(t=>t.id===id));if(tiles.some(t=>!t))return false;
 s.results=s.players.map((p,i)=>{
  const chosen=i===0?tiles:best(p.hand,s.goal).tiles;
  const score=combo(chosen,s.goal);p.chosen=chosen;p.total+=score.total;
  return {playerName:p.name,tiles:chosen,...score,totalScore:p.total}
 });s.phase=s.round===6?'finished':'result';return true;
}
const api={families,goals,deck,combo,best,create,next,pick,submit};if(typeof module!=='undefined')module.exports=api;else global.NestMarket=api;
})(typeof globalThis!=='undefined'?globalThis:this);

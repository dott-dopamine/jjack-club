// Paired natural-wall regression for the beginner practice CPU. No network or member data.
const fs = require('node:fs');
const assert = require('node:assert/strict');
const html = fs.readFileSync('index.html', 'utf8');
const practice = JSON.parse(html.match(/const PRACTICE_TEMPLATE=("(?:\\.|[^"\\])*");/)[1]);
const marker = "/* Beginner practice: evaluate current shape and bonuses only. */";
const oldLookahead = "for(let v=1;v<=11;v++){let s=valid([...h,{v,red:false}],p);if(s)q+=8+s.points}";
assert.equal(practice.split(marker).length, 2, 'one practice CPU change');
assert.ok(!practice.includes(oldLookahead), 'lookahead disabled in practice');
const before = practice.replace(marker, oldLookahead);
const pre = "const MEMBER_PRACTICE=true;let page='game',store={nick:'QA',seed:0,history:[]},nextTimer=0,state=0;const Math=Object.create(globalThis.Math);Math.random=()=>{state=(state+0x6D2B79F5)|0;let t=state;t=Math.imul(t^(t>>>15),t|1);t^=t+Math.imul(t^(t>>>7),t|61);return ((t^(t>>>14))>>>0)/4294967296};const timers=new Map(),setTimeout=(fn)=>{const k=++nextTimer;timers.set(k,fn);return k},clearTimeout=(k)=>timers.delete(k),$=()=>({close(){}}),go=()=>{},drawGame=()=>{},toast=()=>{},save=()=>{},JjackSound={stop(){},unlock(){},play(){}};\n";
const post = "let draws=[],total=0,invalid=0;const realDraw=drawTurn,realFinish=finish;drawTurn=function(i){const before=game.d.length,expected=game.d.at(-1)?.id;realDraw(i);if(game.d.length===before-1){draws[i]++;total++;if(game.drawn!==expected)throw Error('unexpected draw')}};\nfinish=function(i,type,s,loser){if(i>=0){const p=game.p[i],expected=type==='론'?ron(p,game.last.t):valid(p.h,p);if(!expected||expected.points!==s.points)throw Error('invalid win')}realFinish(i,type,s,loser)};\nfunction humanDiscard(p){p.h.sort(cmp);let best=0,quality=-Infinity;for(let j=0;j<p.h.length;j++){let h=p.h.filter((_,k)=>k!==j),q=0;for(let k=0;k<h.length;k++)for(let l=k+1;l<h.length;l++){let dif=Math.abs(h[k].v-h[l].v);if(dif===0)q+=2;else if(dif<=2&&h[k].v<=9&&h[l].v<=9)q+=1}q+=h.filter(t=>t.red||t.v===game.dora.v).length*1.5;if(q>quality){quality=q;best=j}}return best}\nreturn function run(mode,n,seed){state=seed|0;draws=Array(n).fill(0);total=0;timers.clear();setupMode=mode;setupCount=n;setupAssist=true;start();let ids=[game.dora,...game.d,...game.p.flatMap(p=>p.h)].map(x=>x.id);if(ids.length!==44||new Set(ids).size!==44)throw Error('bad deck');let fingerprint=ids.join(',');let steps=0;while(!game.ended&&steps++<500){if(game.phase==='draw'&&game.turn===0){manualDraw()}else if(game.phase==='discard'&&game.turn===0){let p=game.p[0];if(game.drawn!=null&&valid(p.h,p))win();else discard(0,humanDiscard(p))}else if(game.phase==='response'){let p=game.p[0];if(game.last?.i!==0&&ron(p,game.last.t))win();else pass()}else if(timers.size){let [k,fn]=timers.entries().next().value;timers.delete(k);fn()}else throw Error('stuck '+game.phase)}if(!game.ended)throw Error('timeout');if(total!==44-1-(mode==='small'?7:5)*n-game.d.length)throw Error('draw count');if(game.p.reduce((s,p)=>s+p.points,0)!==40*n)throw Error('points sum');if(store.seed!==0||game.result.reward!==0)throw Error('practice reward');let x=game.result.i;store.history.length=0;return {fingerprint,winner:x,own:x>=0?draws[x]:null,humanDraws:draws[0],total,kind:game.result.type}};";
const engine = p => p.slice(p.indexOf('const honors='), p.indexOf('function drawGame(){'));
const reward = practice.match(/function practiceReward\([^\n]+/)[0];
assert.ok(reward.includes('if(MEMBER_PRACTICE)return 0;'));
const make = p => new Function(pre + engine(p) + '\n' + reward + '\n' + post)();
const old = make(before), current = make(practice);
function aggregate(out,r){out.trials++;if(r.winner===0)out.human++;else if(r.winner<0)out.draw++;else{out.cpu++;out.cpuOwnDraws+=r.own;out.cpuEarlyOwn+=r.own<=2?1:0;out.cpuEarlyHuman+=r.humanDraws<=2?1:0;out.cpuEarlyTotal+=r.total<=2?1:0;out.cpuRon+=r.kind==='론'?1:0;out.cpuTsumo+=r.kind==='쯔모'?1:0}return out}
function empty(){return {trials:0,human:0,draw:0,cpu:0,cpuOwnDraws:0,cpuEarlyOwn:0,cpuEarlyHuman:0,cpuEarlyTotal:0,cpuRon:0,cpuTsumo:0}}

const modes = [['base',2],['base',3],['base',4],['base',5],['small',2],['small',3],['large',4],['large',5]];
let totalBefore = empty(), totalAfter = empty();
for (let k=0;k<modes.length;k++){
  const [mode,n] = modes[k], original=empty(), updated=empty();
  // Seed controls the test RNG only. Both versions start with the same unmodified shuffle and deal.
  for(let i=0;i<200;i++){
    const seed=1000000+k*10000+i;
    const a=old(mode,n,seed), b=current(mode,n,seed);
    assert.equal(a.fingerprint,b.fingerprint,'same initial wall/deal');
    aggregate(original,a); aggregate(updated,b); aggregate(totalBefore,a); aggregate(totalAfter,b);
  }
  console.log(JSON.stringify({mode,n,original,updated}));
}
assert.equal(totalBefore.trials,1600);
assert.equal(totalAfter.trials,1600);
assert.ok(totalAfter.human>totalBefore.human,'paired aggregate novice win rate should improve');
assert.ok(totalAfter.cpuEarlyOwn<totalBefore.cpuEarlyOwn,'paired aggregate early CPU wins should decrease');
console.log('PASS: 3200 games, paired wall/deal, legal wins, draw order, point conservation, real member-practice reward zero.');

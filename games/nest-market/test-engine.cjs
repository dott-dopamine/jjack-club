'use strict';
const assert=require('node:assert/strict'),E=require('./engine.js');
function rng(seed){let x=seed>>>0;return()=>{x=(1664525*x+1013904223)>>>0;return x/4294967296}}
assert.equal(E.deck().length,32);assert.equal(new Set(E.deck().map(t=>t.id)).size,32);
const tiles=(...ids)=>ids.map(id=>E.deck().find(t=>t.id===id));
const off={test:()=>false};
assert.equal(E.combo(tiles('0-2','1-2','2-2'),off).total,12);
assert.equal(E.combo(tiles('0-1','0-3','0-5'),off).total,9);
assert.equal(E.combo(tiles('0-1','1-2','2-3'),off).total,8);
assert.equal(E.combo(tiles('0-1','1-3','2-5'),off).total,6);
assert.equal(E.combo(tiles('0-1','1-1','1-5'),off).total,5);
assert.equal(E.combo(tiles('0-1','1-2','2-3'),E.goals[0]).total,11);
assert.throws(()=>E.combo(tiles('0-2','0-2','1-2'),off));
let games=0,rounds=0;
for(let count=2;count<=5;count++)for(let seed=1;seed<=500;seed++){
 const s=E.create(count,rng(seed));let totals=Array(count).fill(0);
 for(let round=1;round<=6;round++){
  assert.equal(s.round,round);assert.equal(s.phase,'draft');assert.equal(s.turn,0);
  assert.equal(s.players[0].hand.length,4);assert.equal(E.pick(s,'fake'),false);
  assert.equal(E.submit(s,[]),false);assert(E.pick(s,s.market[0].id));assert.equal(s.phase,'choose');
  assert(s.players.every(p=>p.hand.length===5));assert.equal(s.market.length,2);
  assert.equal(new Set([...s.market,...s.players.flatMap(p=>p.hand)].map(x=>x.id)).size,count*5+2);
  const ids=E.best(s.players[0].hand,s.goal).tiles.map(t=>t.id);
  assert.equal(E.pick(s,s.market[0].id),false);assert.equal(E.submit(s,[ids[0],ids[0],ids[1]]),false);
  assert(E.submit(s,ids));assert.equal(E.submit(s,ids),false);assert.equal(s.results.length,count);
  s.results.forEach((r,i)=>{assert.equal(r.playerName,s.players[i].name);assert.equal(r.tiles.length,3);totals[i]+=r.total;assert.equal(r.totalScore,totals[i]);assert.equal(s.players[i].total,totals[i]);});
  if(round<6){assert.equal(s.phase,'result');assert(E.next(s))}else{assert.equal(s.phase,'finished');assert.equal(E.next(s),false)}
  rounds++;
 }
 games++;
}
console.log('PASS: '+games+' matches, '+rounds+' rounds; scoring, unique tiles, turn order, invalid and duplicate actions, cumulative totals.');

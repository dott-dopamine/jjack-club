/* DOM contract smoke test without a browser; not a layout or device test. */
'use strict';
const assert=require('node:assert/strict'),fs=require('node:fs'),vm=require('node:vm'),path=require('node:path'),html=fs.readFileSync(path.join(__dirname,'index.html'),'utf8'),E=require('./engine.js');
class El{
 constructor(tag){this.tagName=tag;this.children=[];this.attributes={};this.style={setProperty(){}};this.hidden=false;this.disabled=false;this.dataset={};this.textContent=''}
 append(...els){this.children.push(...els)}
 replaceChildren(...els){this.children=els}
 setAttribute(k,v){this.attributes[k]=v}
 closest(){return this}
 click(){if(!this.disabled)this.onclick?.({target:this})}
}
const map={};for(const id of [...html.matchAll(/ id="([^"]+)"/g)].map(m=>m[1]))map[id]=new El('id');
map.counts.children=Array.from({length:4},(_,i)=>Object.assign(new El('button'),{dataset:{count:String(i+2)}}));
const document={getElementById:id=>{assert(map[id],'missing #'+id);return map[id]},createElement:tag=>new El(tag),createTextNode:t=>t};
const ctx=vm.createContext({document,NestMarket:E,confirm:()=>true,console});
vm.runInContext(html.match(/<script>\s*([\s\S]*?)<\/script>/)[1],ctx);
for(let count=2;count<=5;count++){
 map.counts.onclick({target:map.counts.children[count-2]});map.start.click();
 for(let r=1;r<=6;r++){
  assert.equal(map.round.textContent,r+' / 6');
  assert.equal(map.scores.children.length,count);assert.equal(map.market.children.filter(x=>x.tagName==='button').length>0,true);
  map.market.children[0].click();assert.equal(map.hand.children.length,5);
  assert(map.hand.children.every(t=>t.children[0].tagName==='span' && /^mark mark-[0-3]$/.test(t.children[0].className) && t.children[0].attributes['aria-hidden']==='true'));
  assert.equal(map.submit.disabled,true);
  for(let i=0;i<3;i++)map.hand.children[i].click();
  assert.equal(map.submit.disabled,false);assert.equal(map.hand.children[0].attributes['aria-pressed'],'true');
  map.hand.children[0].click();assert.equal(map.submit.disabled,true);map.hand.children[0].click();assert.equal(map.submit.disabled,false);
  map.submit.click();
  assert.equal(map['result-panel'].hidden,false);assert.equal(map.results.children.length,count);
  if(r<6) map.next.click();else assert.equal(map.winner.hidden,false);
 }
 map.next.click();assert.equal(map.setup.hidden,false);assert.equal(map.game.hidden,true);
}
console.log('PASS: 4 DOM-contract games, 24 rounds; selection, submit, result, winner, restart; no missing IDs.');

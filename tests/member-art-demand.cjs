const assert=require('node:assert/strict'),vm=require('node:vm'),fs=require('node:fs');
// Extract production functions directly, rather than duplicating implementation.
const path=require('node:path');
const source=fs.readFileSync(path.resolve(__dirname,'../index.html'),'utf8');
function extract(a,b){const start=source.indexOf(a),end=source.indexOf(b,start);assert.ok(start>=0&&end>start,'production function marker missing: '+a);return source.slice(start,end)}
const actual=extract('async function fetchMemberArtBatch(ids,my,t){','// Fetch catalog artwork only');
const cache=extract('async function readMemberArtCache(scope,item){','\nconst MEMBER_BG_CACHE_KEY');
const updated=extract('// Fetch catalog artwork only','\n\n');
const items=Array.from({length:43},(_,i)=>({id:'it'+i,slot:['acc','bg','clothes','color','eyes','hat'][i%6],available:i<32,special:i>=32}));
const layer={image:'data:image/png;base64,AAAA',pos:[0,0,100,100],enabled:true};
const fakeArt={front:layer,back:null};
const delay=ms=>new Promise(r=>setTimeout(r,ms));
function harness(code,{disk=new Map,scope='session-A',networkDelay=10,fail=false}={}){
 const log=[],c={console,AbortController,setTimeout,clearTimeout,memberToken:'fixture-token',memberEpoch:1,jjPage:'home',jjShopTab:'normal',jjCategory:'all',economyItems:items,economyOwned:['it0'],memberCatalogArtJob:null,memberArtResolved:new Set,memberArtRequests:new Map,memberArtRetryState:new Map,artOverrides:new Map,avatarColorMasks:new Map,economyEquipped:{},BASE:'https://mock.invalid',KEY:'fixture',MEMBER_ART_CACHE_TTL:600000,memberArtScope:()=>scope,memberArtCacheTask:async(_mode,fn)=>fn({get:key=>disk.get(JSON.stringify(key)),put:row=>disk.set(JSON.stringify([row.scope,row.item]),row)}),safeArt:a=>a?.front===layer||a?.front?.image===layer.image,memberArtRetryReady:id=>!c.memberArtRetryState.has(id),memberArtNoteFailure:id=>c.memberArtRetryState.set(id,{count:1}),memberArtClearFailure:id=>c.memberArtRetryState.delete(id),scheduleMemberArtRetry:()=>{},refreshMemberArtCard:()=>{},refreshMemberBackground:()=>{},storeMemberBg:()=>{},jjShopPreview:()=>{},prepareAvatarColorMasks:async()=>{c.avatarColorMasks.set('overalls','mask')},workshopArtItem:()=>true,jjEconomyRows:()=>items.filter(x=>c.jjPage==='closet'?c.economyOwned.includes(x.id):c.jjShopTab==='special'?x.special:x.available&&!x.special),fetch:async(_url,o)=>{let {items}=JSON.parse(o.body);log.push(items);await delay(networkDelay);return {ok:!fail,status:fail?401:200,json:async()=>fail?{ok:false,code:'session_invalid'}:{ok:true,art:Object.fromEntries(items.map(x=>[x,fakeArt]))}}},fetchJjackArt:()=>{throw Error('unexpected single fallback')},roomSafeLook:look=>Object.fromEntries(Object.entries(look).filter(([k,v])=>['hat','acc','clothes','bg','eyes','color'].includes(k)&&typeof v==='string')),bird:(look,size)=>JSON.stringify({look,size,loaded:Object.values(look).filter(x=>c.artOverrides.has(x))}),applySceneBackground:()=>{}};
 vm.createContext(c);vm.runInContext(cache+'\n'+actual+'\n'+code,c);
 return {c,log,disk,run:()=>c.fetchMemberArt()};
}
(async()=>{
 let h=harness(updated);await h.run();assert.equal(h.log.length,0);
 h.c.jjPage='shop';await h.run();assert.equal(h.log.length,4);assert.equal(h.log.flat().length,32);assert.ok(h.log.every(x=>x.length<=8));
 await h.run();assert.equal(h.log.length,4);
 h.c.jjShopTab='special';await h.run();assert.equal(h.log.length,6);assert.equal(h.log.flat().length,43);
 h.c.jjShopTab='limited';await h.run();assert.equal(h.log.length,6);
 const warm=harness(updated,{disk:h.disk});warm.c.jjPage='shop';await warm.run();assert.equal(warm.log.length,0);assert.equal(warm.c.memberArtResolved.size,32);warm.c.jjShopTab='special';await warm.run();assert.equal(warm.log.length,0);assert.equal(warm.c.memberArtResolved.size,43);
 const other=harness(updated,{disk:h.disk,scope:'session-B'});other.c.jjPage='shop';await other.run();assert.equal(other.log.length,4);
 const closet=harness(updated);closet.c.jjPage='closet';await closet.run();assert.equal(closet.log.length,1);assert.equal(closet.log[0].length,1);
 const cat=harness(updated);cat.c.jjPage='shop';cat.c.jjCategory='hat';await cat.run();assert.equal(cat.log.length,1);assert.equal(cat.log[0].length,5);cat.c.jjCategory='all';await cat.run();assert.equal(cat.log.flat().length,32);
 const swap=harness(updated,{networkDelay:20});swap.c.jjPage='shop';const first=swap.run();swap.c.jjShopTab='special';void swap.run();await first;while(swap.c.memberCatalogArtJob)await swap.c.memberCatalogArtJob;assert.ok(swap.c.memberArtResolved.has('it42'));assert.ok(swap.log.flat().length<43);
 const stopped=harness(updated,{networkDelay:20});stopped.c.jjPage='shop';const pending=stopped.run();stopped.c.jjPage='home';await pending;assert.equal(stopped.log.flat().length,16);
 const remote=harness(updated,{networkDelay:20});const av={isConnected:true};const otherAv={isConnected:true};remote.c.renderMemberRemotePortrait(av,{hat:'it5',eyes:'it4'},112);remote.c.renderMemberRemotePortrait(otherAv,{hat:'it5',acc:'it0'},82);await delay(60);assert.equal(remote.log.flat().length,3);assert.equal(JSON.parse(av.innerHTML).loaded.length,2);assert.equal(JSON.parse(otherAv.innerHTML).loaded.length,2);
 const disconnected={isConnected:true};remote.c.renderMemberRemotePortrait(disconnected,{bg:'it1'},112);disconnected.isConnected=false;await delay(60);assert.equal(JSON.parse(disconnected.innerHTML).loaded.length,0);
 const local={isConnected:true};const n=remote.log.length;remote.c.renderMemberRemotePortrait(local,{bg:'it7'},112,false);await delay(30);assert.equal(remote.log.length,n);
 const logout=harness(updated,{networkDelay:20});const oldAv={isConnected:true};logout.c.renderMemberRemotePortrait(oldAv,{hat:'it5'},112);logout.c.memberEpoch++;logout.c.memberToken='new-token';await delay(60);assert.equal(JSON.parse(oldAv.innerHTML).loaded.length,0);assert.equal(logout.c.memberArtResolved.size,0);
 const denied=harness(updated,{fail:true});denied.c.jjPage='shop';await denied.run();assert.equal(denied.log.length,4);assert.equal(denied.c.memberArtResolved.size,0);await denied.run();assert.equal(denied.log.length,4);
 console.log(JSON.stringify({newHome:{requests:0,items:0},normalCold:{requests:4,items:32},specialAdditional:{requests:2,items:11},samePageReentry:{requests:0},warmReloadSameScope:{requests:warm.log.length,items:warm.c.memberArtResolved.size},freshScope:{requests:other.log.length},closetCold:{requests:closet.log.length,items:closet.log.flat().length},remotePlayers:{uniqueItems:3},switchDuringLoad:{requests:swap.log.length,items:swap.log.flat().length},leftShopDuringLoad:{requests:stopped.log.length,items:stopped.log.flat().length},passed:['max batch 8','tab/category refresh','no hidden catalog loads','same-session cached reload','scope isolation','game portrait repaint','no duplicate remote artwork','detached/avatar logout safety','invalid session no fallback','local practice no fetch']},null,2));
})().catch(e=>{console.error(e);process.exit(1)});

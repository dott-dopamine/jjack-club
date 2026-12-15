// No live writes: execute only the V3 workshop extension with a mocked DOM/server.
const assert=require('node:assert/strict'),fs=require('node:fs'),vm=require('node:vm');
const source=fs.readFileSync('economy-admin-pages.js','utf8'),start=source.indexOf('/* Workshop V3 controlled rollout:');
assert.ok(start>=0);
const make=()=>({style:{},hidden:false,disabled:false,append(...nodes){for(const n of nodes)if(n.id)elements[n.id]=n}});
const elements={};
for(const id of ['art-v3-pilot','art-save'])elements[id]=make();
let legacy=0,requests=[],reply={ok:true,storage_v3:true,revision:1};
const ctx={document:{createElement:make,getElementById:id=>elements[id]},$:id=>elements[id],artGeneration:1,artItem:{id:'old',draft:false,published:false,sale_approved:false},artRevision:0,artDemo:false,artLoaded:true,artBusy:false,artDraft:{front:{image:'qa'}},artSaved:null,safeArt:a=>!!a,cloneArt:a=>JSON.parse(JSON.stringify(a)),fillArtSelect(){},artHistoryReset(){},msgArt(){},redrawArt(){},confirm:()=>true,ensureOwnerToken:async()=>'mock-only',BASE:'https://qa.invalid',KEY:'mock',AbortController,setTimeout,clearTimeout,artApi:async(action,extra)=>({ok:true,storage_v3_eligible:extra.item==='new',storage_v3_current:extra.item==='compact'}),fetch:async(url,opts)=>{requests.push(JSON.parse(opts.body));return {ok:reply.ok,json:async()=>reply}}};
elements['art-save'].onclick=async()=>{legacy++};
vm.createContext(ctx);vm.runInContext(source.slice(start),ctx);
const button=elements['art-v3-save-new'];
async function select(id){ctx.artGeneration++;ctx.artItem={id,draft:false,published:false,sale_approved:false};ctx.artRevision=0;await ctx.artApi('get',{item:id});ctx.redrawArt()}
(async()=>{
 await select('old');assert.equal(button.hidden,true);await elements['art-save'].onclick();assert.equal(legacy,1);assert.equal(requests.length,0);
 await select('new');assert.equal(button.hidden,false);await button.onclick();assert.equal(requests[0].commit_new,true);assert.equal(requests[0].test_only,false);assert.equal(ctx.artRevision,1);assert.equal(ctx.artItem.draft,true);assert.equal(button.hidden,true);
 reply={ok:true,storage_v3:true,revision:2};await elements['art-save'].onclick();assert.equal(requests[1].revision,1);assert.equal(ctx.artRevision,2);assert.equal(legacy,1);
 reply={ok:false,code:'backup_required'};await elements['art-save'].onclick();assert.equal(ctx.artRevision,2);assert.equal(legacy,1);assert.equal(ctx.artBusy,false);
 await select('old');assert.equal(button.hidden,true);await elements['art-save'].onclick();assert.equal(legacy,2);
 console.log('V3 workshop controlled save regression passed');
})().catch(e=>{console.error(e);process.exitCode=1});

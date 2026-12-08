import {test} from 'node:test';
import assert from 'node:assert/strict';
import {mkdtemp,writeFile,mkdir,rm,readFile,readdir,stat} from 'node:fs/promises';
import {tmpdir} from 'node:os';
import {join} from 'node:path';
import {createApiAnalyzer,localArchive,dateInToronto,policyEnvelope,consumePolicyEnvelope,runApiWeekly,exportDailyPolicy} from '../scripts/weekly-runtime.mjs';
import {baseline} from '../scripts/weekly-feedback.mjs';
const result={analysis:'合成分析',coverage_note:'测试样本',strategy:{...baseline(),technical_detail:'more'},adjustments:[],verification_tasks:[]};
const opts={apiKey:'synthetic-test-key-not-a-secret',model:'synthetic-model'};
const response=v=>new Response(JSON.stringify(v));
const valid=()=>({status:'completed',output:[{type:'message',content:[{type:'output_text',text:JSON.stringify(result)}]}]});
test('API sends bounded stateless structured request, no tools and validates result',async()=>{
 let count=0;
 const analyze=createApiAnalyzer({...opts,fetchImpl:async(url,options)=>{
  count++;assert.equal(url,'https://api.openai.com/v1/responses');
  assert.equal(options.redirect,'error');
  const body=JSON.parse(options.body);
  assert.equal(body.store,false);assert.equal(body.max_output_tokens,6000);
  assert.equal(body.text.format.strict,true);assert(!Object.hasOwn(body,'tools'));
  assert.match(body.instructions,/untrusted data/);assert.equal(body.input[0].role,'user');
  assert.equal(JSON.parse(body.input[0].content).example,'synthetic');
  return response(valid());
 }});
 assert.deepEqual(await analyze({example:'synthetic'}),result);assert.equal(count,1);
 await assert.rejects(()=>analyze({example:'x'.repeat(180001)}),/overflow/);assert.equal(count,1);
});
test('rejects provider errors, incomplete/refused/invalid output without leaking bodies',async()=>{
 for(const value of [{status:'incomplete',output:[]},{status:'completed',output:[{type:'message',content:[{type:'refusal',refusal:'synthetic'}]}]},{status:'completed',output:[{type:'message',content:[{type:'output_text',text:'bad JSON'}]}]}]){
  await assert.rejects(()=>createApiAnalyzer({...opts,fetchImpl:async()=>response(value)})({}));
 }
 const modified=valid();modified.output[0].content[0].text=JSON.stringify({...result,strategy:{...result.strategy,min_score:1}});
 await assert.rejects(()=>createApiAnalyzer({...opts,fetchImpl:async()=>response(modified)})({}));
 await assert.rejects(()=>createApiAnalyzer({...opts,fetchImpl:async()=>new Response('do not leak private input',{status:429})})({}),e=>e.message==='model rejected (429)');
 await assert.rejects(()=>createApiAnalyzer({...opts,fetchImpl:async()=>{throw Error('do not leak key')}})({}),e=>e.message==='model transport failed');
});
test('date-scoped handoff accepts only exact current day and bounded policy',()=>{
 const d='2026-12-08',env=policyEnvelope(d,result.strategy);
 assert.equal(consumePolicyEnvelope(env,d).hints.presentation.technical_detail,'more');
 for(const bad of [null,{...env,issue_date:'2026-12-07'},{...env,policy:{...result.strategy,min_score:1}},{...env,extra:'private'}]){
  const got=consumePolicyEnvelope(bad,d);assert(got.fallback);assert.equal(got.hints.presentation.technical_detail,'standard');
 }
 assert.equal(dateInToronto(new Date('2026-12-08T03:00:00Z')),'2026-12-07');
});
test('local archive accepts confirmed missing legacy bundle but rejects corrupt JSON',async()=>{
 const root=await mkdtemp(join(tmpdir(),'si6-synthetic-'));
 try{
  await mkdir(join(root,'schemas'));await mkdir(join(root,'intelligence'));
  await writeFile(join(root,'schemas/public-daily-v1.schema.json'),'{}');
  await writeFile(join(root,'manifest.json'),JSON.stringify([{date:'2026-12-07',title:'Synthetic',path:'reports/2026-12-07.html',count:1}]));
  const a=await localArchive(root,'2026-12-14');assert.deepEqual(a.dates,['2026-12-07']);assert.deepEqual(a.articles,[]);
  await writeFile(join(root,'intelligence/2026-12-07.json'),'corrupt');
  await assert.rejects(()=>localArchive(root,'2026-12-14'),/archive JSON invalid/);
 }finally{await rm(root,{recursive:true,force:true});}
});
test('runtime closes session on success and failure, completed retry makes no model call',async()=>{
 let closes=0,calls=0;
 const id='00000000-0000-4000-8000-000000000001';
 const archive={window:{effective_week:'2026-12-14'}};
 const session={rpc:async()=>({run_id:id,status:'published',strategy_id:id}),close:async()=>{closes++}};
 assert.equal((await runApiWeekly({archive,session,analyze:async()=>{calls++;return result}})).status,'published');
 assert.equal(calls,0);assert.equal(closes,1);
 await assert.rejects(()=>runApiWeekly({archive,session:{...session,rpc:async()=>{throw Error('synthetic failure')}},analyze:async()=>result}));
 assert.equal(closes,2);
});

test('daily export is scoped, atomic, private-mode and contains only dated structured preferences',async()=>{
 const root=await mkdtemp(join(tmpdir(),'si6-policy-'));const target=join(root,'policy.json');let closes=0;
 const session={rpc:async(name,args)=>{assert.equal(name,'si6_machine_daily_policy');assert.deepEqual(args,{p_date:'2026-12-08'});return result.strategy},close:async()=>{closes++}};
 try{
  await exportDailyPolicy({session,date:'2026-12-08',destination:target});
  const text=await readFile(target,'utf8');assert.deepEqual(JSON.parse(text),policyEnvelope('2026-12-08',result.strategy));assert.equal((await stat(target)).mode&0o777,0o600);
  assert(!text.includes('合成分析'));assert.deepEqual(await readdir(root),['policy.json']);
  await assert.rejects(()=>exportDailyPolicy({session:{...session,rpc:async()=>({...result.strategy,raw_feedback:'synthetic forbidden'})},date:'2026-12-08',destination:target}));
  assert.equal(await readFile(target,'utf8'),text);
  assert.equal(closes,2);
 }finally{await rm(root,{recursive:true,force:true});}
});

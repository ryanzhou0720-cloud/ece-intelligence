import {test} from 'node:test';
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {loadArchive,prepareWeekly,executePreparedRun,dailyHints,runWeeklyWithRpc,readDailyHints,finalizeWeeklyWithRpc,CONSOLIDATION_INSTRUCTION,strategyCoverageEvidence} from '../scripts/weekly-runner.mjs';
import {baseline} from '../scripts/weekly-feedback.mjs';
const schema=JSON.parse(readFileSync(new URL('../schemas/public-daily-v1.schema.json',import.meta.url)));
const issue={date:'2026-12-07',title:'Synthetic issue',summary:'Synthetic context',path:'reports/2026-12-07.html',count:1};
const old={...issue,date:'2026-11-30',path:'reports/2026-11-30.html'};
const art={id:'a-test',event_id:'event-test',category:'frontier',title:'Synthetic article',event_date:null,event_date_note:null,source_ids:['s-test'],qualifying_source_id:'s-test',technology_ids:['tech-memory','tech-unmapped'],entity_ids:[],metrics:[],facts:'synthetic facts',analysis:'synthetic analysis',conclusion:'synthetic conclusion',confidence:'medium',confidence_reason:'test',connections:[],new_development:null,editorial_score:{policy:'si6-editorial-v1',ratings:{engineering_innovation:8,architecture_impact:8,data_completeness:8},rationale:{engineering_innovation:'test',architecture_impact:'test',data_completeness:'test'},total_tenths:240,rank:1}};
const bundle={schema_version:'1.0.0',report_date:issue.date,window:{start:'2026-12-06T10:00:00-05:00',end:'2026-12-07T10:00:00-05:00',timezone:'America/Toronto'},report:{title:issue.title,summary:'test',watch_indicators:[],report_path:issue.path,count:1,tags:[]},sources:[{id:'s-test',title:'Synthetic',original_title:null,publisher:'test',author:null,url:'https://example.com',published_at:'2026-12-07T08:00:00-05:00',published_date:issue.date,updated_at:null,kind:'primary',window_basis:'first_publication',verification_note:'synthetic'}],articles:[art],graph_delta:{nodes:[],edges:[]},radar_delta:[],synthesis:{themes:[],historical_context:null,public_outlooks:[],research_topics:[]}};
const id=n=>'00000000-0000-4000-8000-'+String(n).padStart(12,'0');
const archive=()=>loadArchive({manifest:[issue,old],schema,effectiveWeek:'2026-12-14',readBundle:async d=>d===issue.date?bundle:null});
const m={run_id:id(1),effective_week:'2026-12-14',cutoff:'2026-12-14T02:00:00Z',revision_ids:[id(2),id(3)]};
const change={sequence:3,revision_id:id(3),kind:'article',target_id:'a-test',occurred_at:'2026-12-13T12:00:00.123456+00:00',operation:'upsert',feedback:{value_score:4,evaluation:'synthetic',note:'excluded legacy'}};
const result={analysis:'synthetic',coverage_note:'limited',strategy:{...baseline(),priority_topics:['memory'],technical_detail:'more'},adjustments:[{key:'adj-depth',label:'depth',detail:'synthetic'}],verification_tasks:[]};
test('verified archive and legacy issue, conservative exact topic mapping',async()=>{const a=await archive();assert.deepEqual(a.dates,[issue.date]);assert.deepEqual(a.articles,[{id:'a-test',report_date:issue.date,topics:['memory']}]);assert(a.issueMap.has(old.date));await assert.rejects(()=>loadArchive({manifest:[issue],schema,effectiveWeek:m.effective_week,readBundle:async()=>({...bundle,report_date:old.date})}));await assert.rejects(()=>loadArchive({manifest:[issue],schema,effectiveWeek:m.effective_week,readBundle:async()=>{throw Error('transport')}}));});
test('pinned exact acknowledgment, verified context, no legacy note',async()=>{const p=prepareWeekly({archive:await archive(),manifest:m,snapshot:[change],changes:[change]});assert.deepEqual(p.ack_revision_ids,m.revision_ids);assert(p.needs_analysis);assert.equal(p.payload.article_scores.value_score.mean,4);assert.equal(p.payload.public_context[0].facts,'synthetic facts');assert(!JSON.stringify(p).includes('excluded legacy'));});
test('unknown target, wrong week and unpinned change fail closed',async()=>{const a=await archive();const input={archive:a,manifest:m,snapshot:[],changes:[change]};assert.throws(()=>prepareWeekly({...input,changes:[{...change,target_id:'a-unknown'}]}));assert.throws(()=>prepareWeekly({...input,changes:[{...change,revision_id:id(9)}]}));assert.throws(()=>prepareWeekly({...input,manifest:{...m,cutoff:'2026-12-14T03:00:00Z'}}));});
test('late legacy issue and weekly output feedback with trusted version context',async()=>{const a=await archive();const p=prepareWeekly({archive:a,manifest:m,snapshot:[],changes:[{...change,kind:'issue',target_id:old.date},{...change,sequence:2,revision_id:id(2),kind:'strategy',target_id:id(8)+'/adj-depth',feedback:{disposition:'revise'},context:'synthetic immutable version'}]});assert(p.needs_analysis);assert.equal(p.payload.public_context[0].id,old.date);assert(p.payload.changes.some(c=>c.feedback.context==='synthetic immutable version'));});
test('empty run skips model; pending proposal triggers review',async()=>{const a=await archive(),input={archive:a,manifest:{...m,revision_ids:[]},snapshot:[],changes:[]};const p=prepareWeekly(input);let skips=0;assert.equal((await executePreparedRun(p,{skip:async()=>{skips++},analyze:async()=>{throw Error('unexpected model')},publish:async()=>{throw Error('unexpected publish')}})).status,'skipped');assert.equal(skips,1);assert(prepareWeekly({...input,pendingProposal:{policy:baseline()}}).needs_analysis);});
test('single model pass then valid atomic publication; invalid output or failure never published',async()=>{const p=prepareWeekly({archive:await archive(),manifest:m,snapshot:[change],changes:[change]});let calls=0,writes=0;const publish=async(r,v,ack)=>{writes++;assert.equal(r,m.run_id);assert.deepEqual(ack,m.revision_ids);assert.deepEqual(v,result);return id(9);};assert.equal((await executePreparedRun(p,{analyze:async()=>{calls++;return result},publish})).version_id,id(9));assert.equal(calls,1);assert.equal(writes,1);await assert.rejects(()=>executePreparedRun(p,{analyze:async()=>({...result,strategy:{...baseline(),min_score:0}}),publish}));await assert.rejects(()=>executePreparedRun(p,{analyze:async()=>{throw Error('synthetic model failure')},publish}));assert.equal(writes,1);assert.equal(dailyHints(result.strategy).presentation.technical_detail,'more');assert(!JSON.stringify(dailyHints(result.strategy)).includes('synthetic'));});

test('scoped RPC orchestration and repeat-completion avoid model calls',async()=>{const a=await archive();let calls=0,published=false;const rpc=async(name,args)=>{if(name==='si6_machine_weekly_begin')return published?{run_id:m.run_id,status:'published',strategy_id:id(9)}:{...m,status:'open'};if(name==='si6_machine_weekly_input')return {manifest:m,snapshot:[change],changes:[change]};if(name==='si6_machine_weekly_publish'){assert.deepEqual(args.p_ack,m.revision_ids);published=true;return id(9);}throw Error('unexpected RPC');};const run=()=>runWeeklyWithRpc({rpc,archive:a,analyze:async()=>{calls++;return result;}});assert.equal((await run()).status,'published');assert.equal((await run()).version_id,id(9));assert.equal(calls,1);assert.equal((await readDailyHints({rpc:async()=>result.strategy,date:issue.date})).hints.presentation.technical_detail,'more');assert.equal((await readDailyHints({rpc:async()=>{throw Error('network')},date:issue.date})).fallback,true);});

test('healthy zero new feedback keeps non-neutral strategy without model, publish or finalization',async()=>{
  const previous={...baseline(),priority_topics:['memory'],technical_detail:'more'};
  const input={archive:await archive(),manifest:{...m,revision_ids:[]},snapshot:[change],changes:[],previousStrategy:previous};
  const prepared=prepareWeekly(input);
  assert.equal(prepared.needs_analysis,false);
  let skipped=0;
  const out=await executePreparedRun(prepared,{skip:async()=>{skipped++;},analyze:async()=>{throw Error('unexpected model');},publish:async()=>{throw Error('unexpected strategy version');}});
  assert.equal(out.status,'skipped');assert.equal(skipped,1);
  assert.deepEqual(prepared.payload.previous_strategy,previous);
  assert(prepareWeekly({...input,outstanding:['synthetic unresolved anomaly']}).needs_analysis);
  assert(prepareWeekly({...input,pendingProposal:{policy:previous}}).needs_analysis);
});

const reviewNow='2026-12-14T14:01:00.000Z';
const reviewInput={status:'ready',run_id:id(1),effective_week:m.effective_week,original:result,proposal:{analysis_id:id(10),strategy_id:id(11),published_at:'2026-12-14T02:05:00.123456+00:00',adjustment_keys:['adj-depth']},revision_ids:[],changes:[]};
const correction={sequence:9,revision_id:id(12),kind:'strategy',target_id:id(11)+'/adj-depth',occurred_at:'2026-12-14T03:00:00.123456+00:00',operation:'upsert',feedback:{disposition:'revise',evaluation:'synthetic correction'}};
test('Monday no response finalizes existing proposal without another model pass',async()=>{
 let calls=0,writes=0;
 const rpc=async(name,args)=>{if(name==='si6_machine_weekly_review_begin')return reviewInput;assert.equal(name,'si6_machine_weekly_finalize');assert.equal(args.p_result,null);assert.deepEqual(args.p_ack,[]);writes++;return id(11);};
 assert.deepEqual(await finalizeWeeklyWithRpc({rpc,effectiveWeek:m.effective_week,clock:()=>reviewNow,analyze:async()=>{calls++;throw Error('unexpected model')}}),{status:'finalized',version_id:id(11)});
 assert.equal(calls,0);assert.equal(writes,1);
});
test('Monday correction invokes one bounded replacement pass; retry and failure do not write',async()=>{
 let calls=0,writes=0,done=false;
 const rpc=async(name,args)=>{if(name==='si6_machine_weekly_review_begin')return done?{status:'finalized',version_id:id(13)}:{...reviewInput,revision_ids:[id(12)],changes:[correction]};assert.equal(name,'si6_machine_weekly_finalize');assert.deepEqual(args.p_ack,[id(12)]);assert.equal(args.p_result.strategy.technical_detail,'standard');writes++;done=true;return id(13);};
 const options={rpc,effectiveWeek:m.effective_week,clock:()=>reviewNow};
 assert.equal((await finalizeWeeklyWithRpc({...options,analyze:async()=>{throw Error('synthetic failure')}})).status,'fallback');assert.equal(writes,0);
 const run=()=>finalizeWeeklyWithRpc({...options,analyze:async(payload,instruction)=>{calls++;assert.equal(instruction,CONSOLIDATION_INSTRUCTION);assert.equal(payload.feedback.length,1);return {...result,strategy:baseline()};}});
 assert.equal((await run()).version_id,id(13));assert.equal((await run()).version_id,id(13));assert.equal(calls,1);assert.equal(writes,1);
});
test('review manifest mismatch fails closed and zero-feedback week skips finalization',async()=>{
 let writes=0;
 const options={effectiveWeek:m.effective_week,clock:()=>reviewNow,analyze:async()=>{throw Error('unexpected model')}};
 await assert.rejects(()=>finalizeWeeklyWithRpc({...options,rpc:async(name)=>{if(name!=='si6_machine_weekly_review_begin')writes++;return {...reviewInput,revision_ids:[id(12)]};}}),/acknowledgement mismatch/);
 assert.equal((await finalizeWeeklyWithRpc({...options,rpc:async()=>({status:'skipped'})})).status,'skipped');assert.equal(writes,0);
});

test('strategy retirement evidence distinguishes coverage from actual application',async()=>{
  const a=await archive();
  const previous={...baseline(),priority_topics:['memory','eda'],technical_detail:'more'};
  const evidence=strategyCoverageEvidence(a,previous);
  assert.equal(evidence.published_issue_count,1);
  assert.equal(evidence.verified_bundle_count,1);
  assert.deepEqual(evidence.topic_coverage,[
    {topic:'memory',matching_articles:1,last_observed_date:issue.date},
    {topic:'eda',matching_articles:0,last_observed_date:null}
  ]);
  assert.equal(evidence.actual_directive_usage,'unknown');
  assert.equal(evidence.coverage_is_not_usage,true);
  const missing=strategyCoverageEvidence({...a,bundleDates:[]},previous);
  assert.equal(missing.verified_bundle_count,0);
  assert.equal(missing.actual_directive_usage,'unknown');
  assert.equal(missing.topic_coverage[0].last_observed_date,null);
  const prepared=prepareWeekly({archive:a,manifest:{...m,revision_ids:[]},snapshot:[],changes:[],previousStrategy:previous});
  assert.deepEqual(prepared.payload.strategy_coverage,evidence);
  assert.equal(prepared.needs_analysis,false);
  assert.deepEqual(prepared.payload.previous_strategy,previous);
  assert(!JSON.stringify(dailyHints(previous)).includes('strategy_coverage'));
  assert.match(CONSOLIDATION_INSTRUCTION,/not age alone/);
  assert.match(CONSOLIDATION_INSTRUCTION,/not proof/);
});

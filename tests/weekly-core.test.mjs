import {test} from 'node:test';import assert from 'node:assert/strict';
import {outputs,orderWeeklyOutputs,targets,feedback,empty,listOutputs,listTargets,listFeedback,feedbackByTarget,readFeedback,writeFeedback,readOne} from '../assets/weekly-core.mjs';
const v='00000000-0000-4000-8000-000000000001',o={version_id:v,kind:'strategy',week_start:'2026-12-07',status:'active',summary:'synthetic'};
const t={version_id:v,kind:'strategy',target_key:'overall',label:'overall',position:0},a={...t,target_key:'adj-test',position:1};
test('output date, kind, duplicate and status validation',()=>{assert.equal(outputs([o]).length,1);assert.throws(()=>outputs([o,o]));assert.throws(()=>outputs([{...o,week_start:'2026-12-08'}]));assert.throws(()=>outputs([{...o,kind:'analysis'}]));});
test('overall and version-bound adjustment targets',()=>{assert.deepEqual(targets([a,t],o),[t,a]);assert.throws(()=>targets([a],o));assert.throws(()=>targets([t,{...a,version_id:'other'}],o));assert.throws(()=>targets([t,a,a],o));});
test('optional rating/comment/disposition independently',()=>{assert(empty(feedback()));assert.equal(feedback({evaluation:'test'}).evaluation,'test');assert.equal(feedback({rating:5}).rating,5);assert.equal(feedback({disposition:'oppose'},a.target_key).disposition,'oppose');assert.throws(()=>feedback({rating:0}));assert.throws(()=>feedback({rating:3},a.target_key));assert.throws(()=>feedback({disposition:'support'}));});
test('bounded scoped requests and deletion when empty',()=>{assert.match(listOutputs('analysis').path,/kind=eq.analysis/);assert.throws(()=>listOutputs('bad'));assert.match(listTargets(v).path,/version_id=eq/);assert.match(listFeedback(v).path,/limit=101/);const r=writeFeedback(v,'overall',{evaluation:'test'});assert.equal(r.method,'POST');assert(!r.path.includes('test'));assert(!('owner_id' in r.body));assert.equal(writeFeedback(v,'overall',{}).method,'DELETE');assert.throws(()=>readFeedback('bad','overall'));});
test('feedback list validates targets, duplicate rows and readback',()=>{assert.deepEqual(feedbackByTarget([{target_key:a.target_key,disposition:'revise'}],[t,a]),[null,{rating:null,evaluation:null,disposition:'revise'}]);assert.throws(()=>feedbackByTarget([{target_key:'adj-bad'}],[t,a]));assert.throws(()=>feedbackByTarget([{target_key:'overall'},{target_key:'overall'}],[t,a]));assert.equal(readOne([],'overall'),null);});

test('empty coverage note from a valid weekly result is displayable',()=>{
 assert.equal(outputs([{...o,coverage_note:''}])[0].coverage_note,'');
 assert.throws(()=>outputs([{...o,coverage_note:'x'.repeat(4001)}]));
});
test('current week prefers finalized version, while retaining proposal and historical feedback targets',()=>{
 const p={...o,version_id:'00000000-0000-4000-8000-000000000002',status:'proposed',created_at:'2026-12-07T03:00:00Z'};
 const s={...o,version_id:'00000000-0000-4000-8000-000000000003',status:'superseded',created_at:'2026-12-07T04:00:00Z'};
 const older={...o,version_id:'00000000-0000-4000-8000-000000000004',week_start:'2026-11-30'};
 assert.deepEqual(orderWeeklyOutputs([p,s,older,o],'strategy').map(x=>x.version_id),[v,p.version_id,s.version_id,older.version_id]);
 assert.equal(writeFeedback(p.version_id,'overall',{evaluation:'synthetic'}).body.version_id,p.version_id);
});

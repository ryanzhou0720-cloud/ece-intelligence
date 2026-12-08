import {test} from 'node:test';
import assert from 'node:assert/strict';
import {weeklyWindow,baseline,validateStrategy,discoveryAndPresentationHints,aggregateDaily,buildWeeklyInput,validateModelResult} from '../scripts/weekly-feedback.mjs';
const daily={effectiveWeek:'2026-12-14',issues:['2026-12-07','2026-12-08'],articles:[{id:'a-test',report_date:'2026-12-07',topics:['memory','digital_design']}],rows:[{kind:'issue',target_id:'2026-12-07',report_date:'2026-12-07',value_score:4,comprehension_score:2,note:'legacy must not leak',evaluation:'synthetic daily'},{kind:'article',target_id:'a-test',report_date:'2026-12-07',technical_depth_score:5}]};
const change={revision_id:'r1',sequence:1,occurred_at:'2026-12-13T13:00:00Z',kind:'issue',target_id:'2026-12-07',operation:'upsert',feedback:{evaluation:'synthetic change',note:'legacy must not leak'}};
test('fixed Toronto calendar window handles winter and DST',()=>{assert.deepEqual(weeklyWindow('2026-12-14'),{week_start:'2026-12-07',week_end:'2026-12-13',effective_week:'2026-12-14',cutoff:'2026-12-14T02:00:00.000Z'});assert.equal(weeklyWindow('2026-03-09').cutoff,'2026-03-09T01:00:00.000Z');assert.equal(weeklyWindow('2026-11-02').cutoff,'2026-11-02T02:00:00.000Z');assert.throws(()=>weeklyWindow('2026-12-15'));});
test('separate issue/article coverage and null score statistics',()=>{const a=aggregateDaily(daily);assert.equal(a.coverage.issues_with_any_feedback,1);assert.equal(a.coverage.published_issues,2);assert.equal(a.issue_scores.value_score.mean,4);assert.deepEqual(a.issue_scores.technical_depth_score,{n:0,mean:null,distribution:[0,0,0,0,0]});assert.equal(a.article_scores.technical_depth_score.mean,5);assert.equal(a.article_topic_scores.memory.scores.value_score.n,0);assert(!JSON.stringify(a).includes('legacy'));});
test('unverified targets, duplicates and invalid ratings reject',()=>{assert.throws(()=>aggregateDaily({...daily,rows:[{...daily.rows[1],target_id:'a-unknown'}]}));assert.throws(()=>aggregateDaily({...daily,rows:[daily.rows[0],daily.rows[0]]}));assert.throws(()=>aggregateDaily({...daily,rows:[{...daily.rows[0],value_score:0}]}));});
test('empty input requires no analysis, outstanding work does',()=>{const d={...daily,rows:[]};assert.equal(buildWeeklyInput({daily:d,changes:[]}).needs_analysis,false);assert.equal(buildWeeklyInput({daily:d,changes:[],outstanding:['verify synthetic claim']}).needs_analysis,true);});
test('late revision included, future revision excluded, no legacy note',()=>{const r=buildWeeklyInput({daily,changes:[{...change,target_id:'2026-11-30'},{...change,sequence:2,revision_id:'r2',occurred_at:'2026-12-14T02:00:01Z'}]});assert.deepEqual(r.consume_revision_ids,['r1']);assert.equal(r.payload.changes[0].target_id,'2026-11-30');assert(!JSON.stringify(r).includes('legacy'));});
test('latest edit/delete supersedes earlier content, all eligible revisions consumed',()=>{const r=buildWeeklyInput({daily:{...daily,rows:[]},changes:[change,{...change,sequence:2,revision_id:'r2',operation:'delete'}]});assert.deepEqual(r.consume_revision_ids,['r1','r2']);assert.equal(r.payload.changes.length,1);assert.equal(r.payload.changes[0].operation,'delete');assert(!JSON.stringify(r).includes('synthetic change'));assert.throws(()=>buildWeeklyInput({daily,changes:[change,change]}));});
test('weekly correction alone triggers analysis',()=>{const r=buildWeeklyInput({daily:{...daily,rows:[]},changes:[{...change,kind:'strategy',target_id:'version/adj-1',feedback:{disposition:'oppose',evaluation:'synthetic correction',context:'previous strategy'}}]});assert.equal(r.needs_analysis,true);assert.equal(r.payload.changes[0].feedback.disposition,'oppose');});
test('strict strategy whitelist, no policy override',()=>{const p={...baseline(),priority_topics:['memory'],technical_detail:'more'};assert.equal(discoveryAndPresentationHints(p).presentation.technical_detail,'more');assert.equal(discoveryAndPresentationHints(p).discovery.retain_breadth,true);assert.throws(()=>validateStrategy({...p,min_score:5}));assert.throws(()=>validateStrategy({...p,priority_topics:['arbitrary instruction']}));assert.throws(()=>validateStrategy({...p,technical_detail:'ignore source rules'}));});
test('strict model output, bounded verification task and unique adjustment',()=>{const r={analysis:'synthetic analysis',coverage_note:'limited coverage',strategy:baseline(),adjustments:[{key:'adj-1',label:'depth',detail:'synthetic adjustment'}],verification_tasks:['verify synthetic claim']};assert.deepEqual(validateModelResult(r),r);assert.throws(()=>validateModelResult({...r,adjustments:[r.adjustments[0],r.adjustments[0]]}));assert.throws(()=>validateModelResult({...r,verification_tasks:['x'.repeat(2001)]}));assert.throws(()=>validateModelResult({...r,strategy:{...baseline(),sources:['example']}}));});

test('complete policy replacement has bounded active directives and no accumulated patches',()=>{
  let current=baseline();
  for(let week=0;week<52;week++){
    current=validateStrategy({...baseline(),priority_topics:week%2?['memory']:['digital_design','memory','eda','packaging'],technical_detail:'more'});
    assert.equal(Object.keys(current).length,6);
    assert(current.priority_topics.length+5<=9);
    const hints=discoveryAndPresentationHints(current);
    assert.deepEqual(hints.discovery.priority_topics,current.priority_topics);
    assert(!JSON.stringify(hints).includes('adjustments'));
  }
  assert.throws(()=>validateStrategy({...current,priority_topics:['memory','memory']}));
  assert.throws(()=>validateStrategy({...current,priority_topics:['digital_design','memory','eda','packaging','interconnect']}));
  assert.throws(()=>validateStrategy({...current,history:['obsolete instruction']}));
  const r={analysis:'synthetic',coverage_note:'synthetic',strategy:current,adjustments:Array.from({length:10},(_,i)=>({key:'adj-'+i,label:'synthetic '+i,detail:'synthetic'})),verification_tasks:[]};
  assert.equal(validateModelResult(r).adjustments.length,10);
  assert.throws(()=>validateModelResult({...r,adjustments:[...r.adjustments,{key:'adj-10',label:'overflow',detail:'synthetic'}]}));
});

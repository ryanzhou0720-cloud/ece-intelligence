import assert from 'node:assert/strict';
import {calculateScore, selectCandidates} from '../scripts/select-intelligence.mjs';
const window={start:'2026-12-06T10:00:00-05:00',end:'2026-12-07T10:00:00-05:00'};
function candidate(n, scores=[8,8,8], overrides={}){
  return {id:'a-test-'+String(n).padStart(2,'0'),event_id:'event-test-'+n,category:'frontier',verified:true,allowed_source:true,material_novelty:true,evidence_urls:['https://example.invalid/synthetic'],window_basis:'first_publication',published_at:'2026-12-07T08:00:00-05:00',ratings:{engineering_innovation:scores[0],architecture_impact:scores[1],data_completeness:scores[2]},rationale:{engineering_innovation:'synthetic test',architecture_impact:'synthetic test',data_completeness:'synthetic test'},...overrides};
}
const run = candidates => selectCandidates({window,candidates});
const cases = [
  ['exact threshold passes; 7.49-equivalent below threshold excluded',()=>{const r=run([candidate(1,[7.5,7.5,7.5]),candidate(2,[7.5,7.5,7.4])]);assert.equal(r.selected_count,1);assert.equal(r.selected[0].score,7.5);assert.equal(r.audit[1].reason,'below_7_5');}],
  ['top 10 descending without category quotas',()=>{const r=run(Array.from({length:13},(_,i)=>candidate(i+1,[8+i/10,8+i/10,8+i/10])));assert.equal(r.selected_count,10);assert.equal(r.selected[0].id,'a-test-13');assert.equal(r.selected.at(-1).id,'a-test-04');assert.equal(r.shortfall,0);}],
  ['no padding; 0 candidates valid selection result',()=>{assert.equal(run([]).shortfall,10);assert.equal(run([candidate(1)]).shortfall,9);}],
  ['dedupe distinct source reports of same event',()=>{const r=run([candidate(1,[8,8,8]),candidate(2,[9,9,9],{event_id:'event-test-1'})]);assert.equal(r.selected_count,1);assert.equal(r.selected[0].id,'a-test-02');}],
  ['ties prefer completeness then ID',()=>{const r=run([candidate(1,[8,8,8]),candidate(2,[7,8,9]),candidate(3,[7,8,9])]);assert.deepEqual(r.selected.map(c=>c.id),['a-test-02','a-test-03','a-test-01']);}],
  ['reject high scoring stale, unverified, duplicate history, unapproved, and insufficient rationale',()=>{const r=run([candidate(1,[10,10,10],{published_at:window.start}),candidate(2,[10,10,10],{verified:false}),candidate(3,[10,10,10],{material_novelty:false}),candidate(4,[10,10,10],{allowed_source:false}),candidate(5,[10,10,10],{rationale:{}}),candidate(6,[10,10,10],{published_at:'2026-12-07'})]);assert.equal(r.selected_count,0);}],
  ['material update only with verified new development',()=>{const r=run([candidate(1,[9,9,9],{window_basis:'material_update',published_at:'2025-01-01T00:00:00Z',updated_at:window.end,new_development:'synthetic new evidence'}),candidate(2,[9,9,9],{window_basis:'material_update',updated_at:window.end})]);assert.equal(r.selected_count,1);}],
  ['invalid, missing and excessive precision rejected',()=>{for(const x of [0,11,NaN,null,'9',7.55])assert.throws(()=>calculateScore({engineering_innovation:x,architecture_impact:8,data_completeness:8}));assert.equal(run([candidate(1,[8,8,undefined])]).selected_count,0);}],
  ['wrong window and duplicate IDs rejected',()=>{assert.throws(()=>selectCandidates({window:{...window,start:'2026-12-06T11:00:00-05:00'},candidates:[]}));assert.throws(()=>run([candidate(1),candidate(1)]));assert.throws(()=>selectCandidates({window:{start:'2026-12-06T09:00:00-05:00',end:'2026-12-07T09:00:00-05:00'},candidates:[]}));}],
  ['not rounded up near boundary',()=>{assert.equal(calculateScore({engineering_innovation:7.4,architecture_impact:7.5,data_completeness:7.5}).total_tenths,224);assert.equal(run([candidate(1,[7.4,7.5,7.5])]).selected_count,0);}]
];
for(const [name,fn] of cases){fn();console.log('PASS '+name);}
console.log(cases.length+' selection tests passed');

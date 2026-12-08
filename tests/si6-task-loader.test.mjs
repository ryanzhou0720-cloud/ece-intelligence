import {test} from 'node:test';
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {createHash} from 'node:crypto';
import {loadSi6TaskRuntime,SOURCE_REVISION} from '../scripts/si6-task-loader.mjs';
const fetchFile=async ({ref,path})=>{
 assert.equal(ref,SOURCE_REVISION);
 const content=readFileSync(new URL('../'+path,import.meta.url),'utf8');
 const bytes=Buffer.from(content,'utf8');
 const sha=createHash('sha1').update('blob '+bytes.length+'\0').update(bytes).digest('hex');
 return {content,sha};
};
const window={start:'2026-12-06T10:00:00-05:00',end:'2026-12-07T10:00:00-05:00',timezone:'America/Toronto'};
const candidate={id:'a-synthetic-test',event_id:'event-synthetic',category:'frontier',verified:true,allowed_source:true,material_novelty:true,evidence_urls:['https://example.com/test'],window_basis:'first_publication',published_at:'2026-12-07T08:00:00-05:00',ratings:{engineering_innovation:8,architecture_impact:8,data_completeness:8},rationale:{engineering_innovation:'synthetic',architecture_impact:'synthetic',data_completeness:'synthetic'}};
test('isolated pinned modules execute daily and weekly code',async()=>{
 const r=await loadSi6TaskRuntime(fetchFile);
 const p=r.validateStrategy(r.baseline());
 assert(r.dailyHints(p).discovery.retain_breadth);
 assert.equal(r.selectCandidates({window,candidates:[candidate]}).selected_count,1);
 assert.equal(r.selectCandidates({window,candidates:[]}).selected_count,0);
 assert.equal(r.weeklyWindow('2026-12-14').cutoff,'2026-12-14T02:00:00.000Z');
 assert.throws(()=>r.validateStrategy({...p,min_score:1}));
 assert.equal(typeof r.runWeeklyWithRpc,'function');
 assert.equal(typeof r.finalizeWeeklyWithRpc,'function');
});
test('public evidence URL validation is conservative and portable',async()=>{
 const r=await loadSi6TaskRuntime(fetchFile);
 for(const u of ['https://example.com/a?q=2','http://a.example.com:8080/test','https://example.com/%E4%B8%AD'])assert(r.publicEvidenceUrl(u));
 for(const u of ['javascript:alert(1)','https://user@example.com','https://127.0.0.1/a','https://foo..com/a','https://example.com/%zz','https://example.com:99999','https://a.com\\evil','https://a.com/a b'])assert(!r.publicEvidenceUrl(u));
});
test('unexpected source blob fails closed',async()=>{
 await assert.rejects(()=>loadSi6TaskRuntime(async args=>({...await fetchFile(args),sha:'wrong'})),/unexpected source blob/);
});

// Disposable CI database only. Actual PostgreSQL RPCs, synthetic auth identities and model.
import assert from 'node:assert/strict';
import {execFileSync} from 'node:child_process';
import {loadArchive,runWeeklyWithRpc,readDailyHints} from '../scripts/weekly-runner.mjs';
import {baseline} from '../scripts/weekly-feedback.mjs';
const db=process.env.SI6_ISOLATED_TEST_DB;
if(db!=='si6_dev018')throw Error('disposable CI database required');
const q=s=>"'"+String(s).replaceAll("'","''")+"'";
const sql=s=>execFileSync('sudo',['-u','postgres','psql','-X','-Atq','-v','ON_ERROR_STOP=1','-d',db,'-c',s],{encoding:'utf8',stdio:['ignore','pipe','pipe']}).trim();
const owner=sql('select owner_id from si6_private.owner_account where singleton');
const weekly='00000000-0000-4000-8000-000000000101',daily='00000000-0000-4000-8000-000000000102';
const week=sql("select (date_trunc('week',clock_timestamp() at time zone 'America/Toronto')::date-7)::text");
const date=sql("select ("+q(week)+"::date-1)::text");
const day=sql("select ("+q(week)+"::date+1)::text");
assert.equal(sql('select count(*) from si6_private.weekly_runs'),'0');
assert.equal(sql('select count(*) from si6_private.machine_accounts'),'0');
sql("insert into auth.users(id) values("+q(weekly)+"),("+q(daily)+"); insert into si6_private.machine_accounts(scope,account_id) values('weekly',"+q(weekly)+"),('daily',"+q(daily)+"); update si6_private.feedback_journal_origin set started_at=("+q(week)+"::date-30)::timestamp at time zone 'America/Toronto';");
const as=(id,statement)=>sql("begin; set local role authenticated; set local \"request.jwt.claim.sub\"="+q(id)+"; "+statement+"; commit;");
as(owner,"select public.si6_set_adaptation_paused(false)");
as(owner,"insert into public.si6_issue_assessments(report_date,value_score,technical_depth_score,evaluation) values("+q(date)+",4,2,'synthetic depth request')");
 // Adjust only the disposable fixture's event time to test a historical scheduled window.
sql("update si6_private.feedback_journal set occurred_at=("+q(date)+"::date+time '12:00') at time zone 'America/Toronto' where kind='issue' and target_id="+q(date));
const rpc=identity=>async(name,a)=>{
 let call;
 switch(name){
 case 'si6_machine_weekly_begin':call=q(a.p_week)+'::date';break;
 case 'si6_machine_weekly_input':call=q(a.p_run)+"::uuid,array["+a.p_issue_dates.map(q).join(',')+"]::date[],array["+a.p_article_ids.map(q).join(',')+"]::text[]";break;
 case 'si6_machine_weekly_publish':call=q(a.p_run)+'::uuid,'+q(JSON.stringify(a.p_result))+"::jsonb,array["+a.p_ack.map(q).join(',')+"]::uuid[]";break;
 case 'si6_machine_weekly_skip':call=q(a.p_run)+'::uuid';break;
 case 'si6_machine_daily_policy':call=q(a.p_date)+'::date';break;
 default:throw Error('unexpected RPC');
 }
 return JSON.parse(as(identity,"select to_jsonb(public."+name+"("+call+"))"));
};
const archive=await loadArchive({manifest:[{date,title:'Synthetic issue',summary:'Synthetic report',path:'reports/'+date+'.html',count:1}],schema:null,effectiveWeek:week,readBundle:async()=>null});
let modelCalls=0;
const analyze=async payload=>{
 modelCalls++;
 assert.equal(payload.issue_scores.technical_depth_score.mean,2);
 assert.equal(payload.changes.length,1);
 assert.equal(payload.public_context[0].title,'Synthetic issue');
 return {analysis:'Synthetic analysis; one sample only',coverage_note:'Synthetic single issue',strategy:{...baseline(),technical_detail:'more'},adjustments:[{key:'adj-depth',label:'Technical depth',detail:'Add technical detail'}],verification_tasks:[]};
};
const first=await runWeeklyWithRpc({rpc:rpc(weekly),archive,analyze});
assert.equal(first.status,'published');
assert.equal((await runWeeklyWithRpc({rpc:rpc(weekly),archive,analyze})).version_id,first.version_id);
assert.equal(modelCalls,1);
assert.equal(sql('select count(*) from si6_private.weekly_consumed'),'1');
assert.equal(sql("select status from public.si6_weekly_outputs where version_id="+q(first.version_id)),'proposed');
assert.equal((await readDailyHints({rpc:rpc(daily),date:day})).hints.presentation.technical_detail,'standard');
// Simulate accepted active version solely to exercise actual daily read path.
sql("update public.si6_weekly_outputs set status='active' where version_id="+q(first.version_id)+"; update si6_private.weekly_policies set activated_at=("+q(week)+"::date+time '09:30') at time zone 'America/Toronto' where version_id="+q(first.version_id));
const read=await readDailyHints({rpc:rpc(daily),date:day});
assert.equal(read.fallback,false);
assert.equal(read.hints.presentation.technical_detail,'more');
assert(!JSON.stringify(read).includes('Synthetic'));
as(owner,"insert into public.si6_weekly_feedback(version_id,target_key,disposition,evaluation) values("+q(first.version_id)+",'adj-depth','revise','synthetic correction')");
assert.equal(sql("select count(*) from si6_private.feedback_journal where kind='strategy' and target_id="+q(first.version_id+'/adj-depth')),'1');
as(owner,"select public.si6_set_adaptation_paused(true)");
assert.equal((await readDailyHints({rpc:rpc(daily),date:day})).hints.presentation.technical_detail,'standard');
console.log('DEV020D_E2E_PASS: actual PostgreSQL RPC orchestration, synthetic model, idempotency, daily policy and feedback');

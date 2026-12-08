// DEV-020A: deterministic weekly input and constrained editorial preferences.
// No network, credentials, database writes, model calls or scheduling.
import {validDate,validId,scoreFields,cleanAssessment} from '../assets/annotation-core.mjs';
const object=x=>x!==null&&typeof x==='object'&&!Array.isArray(x);
const assert=(v,m)=>{if(!v)throw Error(m);};
const dateAt=(d,n)=>{assert(validDate(d),'date');const t=new Date(d+'T00:00:00Z');t.setUTCDate(t.getUTCDate()+n);return t.toISOString().slice(0,10);};
const monday=d=>validDate(d)&&new Date(d+'T00:00:00Z').getUTCDay()===1;
const instant=x=>typeof x==='string'&&/^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}(?:\.\d{1,3})?(?:Z|[+-]\d{2}:\d{2})$/.test(x)&&validDate(x.slice(0,10))&&Number.isFinite(Date.parse(x));
const bounded=(x,n)=>typeof x==='string'&&[...x].length<=n;
export function weeklyWindow(effectiveWeek){
  assert(monday(effectiveWeek),'effective week must be Monday');
  // Convert the fixed 09:00 Toronto wall time without assuming a constant UTC offset.
  const fmt=new Intl.DateTimeFormat('en-CA',{timeZone:'America/Toronto',year:'numeric',month:'2-digit',day:'2-digit',hour:'2-digit',minute:'2-digit',second:'2-digit',hourCycle:'h23'});
  const guess=Date.parse(effectiveWeek+'T09:00:00Z');
  const p=Object.fromEntries(fmt.formatToParts(new Date(guess)).map(x=>[x.type,x.value]));
  const local=Date.parse(p.year+'-'+p.month+'-'+p.day+'T'+p.hour+':'+p.minute+':'+p.second+'Z');
  return {week_start:dateAt(effectiveWeek,-7),week_end:dateAt(effectiveWeek,-1),effective_week:effectiveWeek,cutoff:new Date(guess+(guess-local)).toISOString()};
}
export const topics=Object.freeze(['digital_design','computer_architecture','memory','interconnect','eda','physical_design','process','packaging','ai_hardware','hardware_security','industry']);
const levels=Object.freeze(['standard','more']);
const policyKeys=['priority_topics','technical_detail','prerequisite_explanations','engineering_tradeoffs','quantitative_evidence','verification_focus'];
export const baseline=()=>({priority_topics:[],technical_detail:'standard',prerequisite_explanations:'standard',engineering_tradeoffs:'standard',quantitative_evidence:'standard',verification_focus:'standard'});
export function validateStrategy(x){
  assert(object(x)&&Object.keys(x).length===policyKeys.length&&policyKeys.every(k=>Object.hasOwn(x,k)),'strategy keys');
  assert(Array.isArray(x.priority_topics)&&x.priority_topics.length<=4&&new Set(x.priority_topics).size===x.priority_topics.length&&x.priority_topics.every(k=>topics.includes(k)),'priority topics');
  const out={priority_topics:[...x.priority_topics]};
  for(const k of policyKeys.slice(1)){assert(levels.includes(x[k]),'preference level');out[k]=x[k];}
  return out;
}
export function discoveryAndPresentationHints(policy){
  const p=validateStrategy(policy);
  // No score thresholds, source controls, publication paths or ranking parameters accepted.
  return {discovery:{priority_topics:p.priority_topics,retain_breadth:true},presentation:{technical_detail:p.technical_detail,prerequisite_explanations:p.prerequisite_explanations,engineering_tradeoffs:p.engineering_tradeoffs,quantitative_evidence:p.quantitative_evidence,verification_focus:p.verification_focus}};
}
function stats(rows){
  return Object.fromEntries(scoreFields.map(k=>{
    const vals=rows.map(r=>r[k]).filter(v=>v!==null);
    return [k,{n:vals.length,mean:vals.length?vals.reduce((a,b)=>a+b,0)/vals.length:null,distribution:[1,2,3,4,5].map(v=>vals.filter(x=>x===v).length)}];
  }));
}
// Registry is supplied by the verified public archive loader. Never infer article identity/topics
// from owner text. Snapshot must already be reconstructed at cutoff by trusted storage.
export function aggregateDaily({effectiveWeek,issues,articles,rows}){
  const window=weeklyWindow(effectiveWeek),inWeek=d=>validDate(d)&&d>=window.week_start&&d<=window.week_end;
  assert(Array.isArray(issues)&&issues.length<=7&&issues.every(inWeek)&&new Set(issues).size===issues.length,'issue registry');
  assert(Array.isArray(articles)&&articles.length<=70,'article registry');
  const registered=new Map();
  for(const a of articles){assert(object(a)&&validId(a.id)&&issues.includes(a.report_date)&&!registered.has(a.id)&&Array.isArray(a.topics)&&a.topics.every(t=>topics.includes(t))&&new Set(a.topics).size===a.topics.length,'article registry');registered.set(a.id,a);}
  assert(Array.isArray(rows)&&rows.length<=77,'daily rows');
  const seen=new Set(),data=[];
  for(const r of rows){
    assert(object(r)&&['issue','article'].includes(r.kind)&&typeof r.target_id==='string'&&issues.includes(r.report_date),'daily target');
    assert(r.kind==='issue'?r.target_id===r.report_date:registered.get(r.target_id)?.report_date===r.report_date,'unverified target');
    const key=r.kind+'/'+r.target_id;assert(!seen.has(key),'duplicate target');seen.add(key);
    const v=cleanAssessment({value_score:r.value_score,technical_depth_score:r.technical_depth_score,comprehension_score:r.comprehension_score,evaluation:r.evaluation});
    delete v.note;
    if(Object.values(v).every(x=>x===null))continue;
    data.push({kind:r.kind,target_id:r.target_id,report_date:r.report_date,...v});
  }
  const issueRows=data.filter(r=>r.kind==='issue'),articleRows=data.filter(r=>r.kind==='article');
  const topicStats=Object.fromEntries(topics.flatMap(t=>{
    const selected=articleRows.filter(r=>registered.get(r.target_id).topics.includes(t));
    return selected.length?[[t,{article_count:selected.length,scores:stats(selected)}]]:[];
  }));
  return {window,coverage:{published_issues:issues.length,issues_with_issue_feedback:issueRows.length,issues_with_any_feedback:new Set(data.map(r=>r.report_date)).size,verified_articles:articles.length,articles_with_feedback:articleRows.length},issue_scores:stats(issueRows),article_scores:stats(articleRows),article_topic_scores:topicStats,evaluations:data.filter(r=>r.evaluation!==null).map(({kind,target_id,report_date,evaluation})=>({kind,target_id,report_date,evaluation}))};
}
// The durable journal must supply only unconsumed changes with stable revision IDs,
// including deletion tombstones. Do not simulate journal completeness with updated_at alone.
export function buildWeeklyInput({daily,changes,previousStrategy=baseline(),outstanding=[]}){
  const aggregated=aggregateDaily(daily);
  const cutoff=Date.parse(aggregated.window.cutoff);
  assert(Array.isArray(changes)&&changes.length<=200,'change limit');
  assert(Array.isArray(outstanding)&&outstanding.length<=30&&outstanding.every(x=>bounded(x,2000)&&x.trim()),'outstanding checks');
  const seen=new Set(),sequences=new Set(),eligible=[];
  for(const c of changes){
    assert(object(c)&&bounded(c.revision_id,128)&&c.revision_id.trim()&&!seen.has(c.revision_id)&&Number.isSafeInteger(c.sequence)&&c.sequence>0&&!sequences.has(c.sequence)&&instant(c.occurred_at)&&['issue','article','analysis','strategy'].includes(c.kind)&&bounded(c.target_id,200)&&c.target_id.trim()&&['upsert','delete'].includes(c.operation),'change');
    seen.add(c.revision_id);sequences.add(c.sequence);
    if(Date.parse(c.occurred_at)>cutoff)continue;
    const weekly=['analysis','strategy'].includes(c.kind);
    const o={revision_id:c.revision_id,sequence:c.sequence,occurred_at:c.occurred_at,kind:c.kind,target_id:c.target_id,operation:c.operation};
    if(c.operation==='upsert'){
      assert(object(c.feedback),'change feedback');
      if(weekly){
        assert(bounded(c.feedback.context,6000)&&c.feedback.context.trim(),'weekly version context');
        const rating=c.feedback.rating??null,disposition=c.feedback.disposition??null,evaluation=c.feedback.evaluation??null;
        assert(rating===null||Number.isInteger(rating)&&rating>=1&&rating<=5,'weekly rating');
        assert(disposition===null||['support','revise','oppose'].includes(disposition),'weekly disposition');
        assert(evaluation===null||bounded(evaluation,20000),'weekly evaluation');
        assert(rating!==null||disposition!==null||evaluation?.trim(),'empty weekly change');
        o.feedback={rating,disposition,evaluation,context:c.feedback.context};
      }else{
        const a=cleanAssessment({value_score:c.feedback.value_score,technical_depth_score:c.feedback.technical_depth_score,comprehension_score:c.feedback.comprehension_score,evaluation:c.feedback.evaluation});delete a.note;assert(Object.values(a).some(x=>x!==null),'empty daily change');o.feedback=a;
      }
    }
    eligible.push(o);
  }
  eligible.sort((a,b)=>a.sequence-b.sequence);
  const latest=new Map();
  for(const c of eligible)latest.set(c.kind+'/'+c.target_id,c);
  // A deleted or superseded comment must not be passed to the model as fresh content.
  const effectiveChanges=[...latest.values()].sort((a,b)=>a.sequence-b.sequence);
  const previous=validateStrategy(previousStrategy);
  const payload={...aggregated,changes:effectiveChanges,previous_strategy:previous,outstanding_checks:[...outstanding]};
  assert(JSON.stringify(payload).length<=500000,'weekly context too large; do not silently truncate');
  return {needs_analysis:eligible.length>0||outstanding.length>0,consume_revision_ids:eligible.map(c=>c.revision_id),payload};
}
export function validateModelResult(result){
  const keys=['analysis','coverage_note','strategy','adjustments','verification_tasks'];
  assert(object(result)&&Object.keys(result).length===keys.length&&keys.every(k=>Object.hasOwn(result,k)),'result keys');
  assert(bounded(result.analysis,20000)&&result.analysis.trim()&&bounded(result.coverage_note,4000),'analysis text');
  const strategy=validateStrategy(result.strategy);
  assert(Array.isArray(result.adjustments)&&result.adjustments.length<=10,'adjustments');
  const seen=new Set();
  const adjustments=result.adjustments.map(a=>{
    assert(object(a)&&Object.keys(a).length===3&&typeof a.key==='string'&&/^adj-[a-z0-9-]{1,80}$/.test(a.key)&&!seen.has(a.key)&&bounded(a.label,200)&&a.label.trim()&&bounded(a.detail,4000)&&a.detail.trim(),'adjustment');
    seen.add(a.key);return {key:a.key,label:a.label,detail:a.detail};
  });
  assert(Array.isArray(result.verification_tasks)&&result.verification_tasks.length<=30&&result.verification_tasks.every(x=>bounded(x,2000)&&x.trim()),'verification tasks');
  return {analysis:result.analysis,coverage_note:result.coverage_note,strategy,adjustments,verification_tasks:[...result.verification_tasks]};
}

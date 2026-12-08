// DEV-019: validated weekly output display and version-scoped optional feedback requests.
import {validDate} from './annotation-core.mjs';
const uuid=x=>typeof x==='string'&&/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(x);
const key=x=>typeof x==='string'&&(x==='overall'||/^adj-[a-z0-9-]{1,80}$/.test(x));
const str=(x,n)=>typeof x==='string'&&x.trim().length>0&&[...x].length<=n;
export function outputs(rows){
  if(!Array.isArray(rows)||rows.length>50)throw Error('outputs');
  const seen=new Set();
  return rows.map(r=>{
    if(!uuid(r?.version_id)||seen.has(r.version_id)||!validDate(r.week_start)||new Date(r.week_start+'T00:00:00Z').getUTCDay()!==1||!str(r.summary,20000)||!(r.coverage_note==null||typeof r.coverage_note==='string'&&[...r.coverage_note].length<=4000)||!(r.kind==='analysis'?r.status==='ready':r.kind==='strategy'&&['proposed','active','superseded'].includes(r.status)))throw Error('output');
    seen.add(r.version_id);return r;
  });
}
// The newest effective-week result is shown first. Within one week, prefer a
// finalized strategy to a proposal or superseded version; retain all targets.
export function orderWeeklyOutputs(rows,kind){
  if(!['analysis','strategy'].includes(kind))throw Error('kind');
  const rank={active:0,proposed:1,superseded:2,ready:0};
  return outputs(rows).filter(x=>x.kind===kind).sort((a,b)=>
    b.week_start.localeCompare(a.week_start)||rank[a.status]-rank[b.status]||
    (Date.parse(b.created_at)||0)-(Date.parse(a.created_at)||0)||
    b.version_id.localeCompare(a.version_id));
}
export function targets(rows,output){
  if(!Array.isArray(rows)||rows.length>101)throw Error('targets');
  const seen=new Set();
  for(const r of rows){
    if(r?.version_id!==output.version_id||r.kind!==output.kind||!key(r.target_key)||seen.has(r.target_key)||!str(r.label,200)||!(r.detail==null||typeof r.detail==='string'&&[...r.detail].length<=4000)||!Number.isInteger(r.position)||r.position<0||r.position>100||(r.target_key==='overall'?r.position!==0:output.kind!=='strategy'||r.position===0))throw Error('target');
    seen.add(r.target_key);
  }
  if(!seen.has('overall'))throw Error('missing overall target');
  return [...rows].sort((a,b)=>a.position-b.position||a.target_key.localeCompare(b.target_key));
}
export function feedback(row={},target='overall'){
  if(!key(target))throw Error('target');
  const rating=row.rating??null,disposition=row.disposition??null,evaluation=row.evaluation??null;
  if(rating!==null&&(!Number.isInteger(rating)||rating<1||rating>5||target!=='overall'))throw Error('rating');
  if(disposition!==null&&(!['support','revise','oppose'].includes(disposition)||target==='overall'))throw Error('disposition');
  if(evaluation!==null&&(typeof evaluation!=='string'||[...evaluation].length>20000))throw Error('evaluation');
  return {rating,evaluation:evaluation?.trim()?evaluation:null,disposition};
}
export const empty=row=>Object.values(row).every(x=>x===null);
const base='/rest/v1/si6_weekly_';
export const listOutputs=kind=>{if(!['analysis','strategy'].includes(kind))throw Error('kind');return {path:base+'outputs?kind=eq.'+kind+'&select=version_id,kind,week_start,status,summary,coverage_note,created_at&order=week_start.desc,created_at.desc,version_id.desc&limit=50',method:'GET'};};
const version=v=>{if(!uuid(v))throw Error('version');return 'version_id=eq.'+encodeURIComponent(v);};
const filter=(v,k)=>{if(!key(k))throw Error('target');return version(v)+'&target_key=eq.'+encodeURIComponent(k);};
export const listTargets=v=>({path:base+'targets?'+version(v)+'&select=version_id,kind,target_key,label,detail,position&limit=101',method:'GET'});
export const listFeedback=v=>({path:base+'feedback?'+version(v)+'&select=target_key,rating,evaluation,disposition&limit=101',method:'GET'});
export function feedbackByTarget(rows,ts){
  if(!Array.isArray(rows)||rows.length>ts.length)throw Error('feedback list');
  const allowed=new Set(ts.map(t=>t.target_key)),map=new Map();
  for(const r of rows){if(!allowed.has(r?.target_key)||map.has(r.target_key))throw Error('feedback target');map.set(r.target_key,feedback(r,r.target_key));}
  return ts.map(t=>map.get(t.target_key)??null);
}
export const readFeedback=(v,k)=>({path:base+'feedback?'+filter(v,k)+'&select=rating,evaluation,disposition',method:'GET'});
export function writeFeedback(v,k,row){
  filter(v,k);const data=feedback(row,k);
  if(empty(data))return {path:base+'feedback?'+filter(v,k),method:'DELETE',prefer:'return=minimal'};
  return {path:base+'feedback?on_conflict=owner_id%2Cversion_id%2Ctarget_key',method:'POST',body:{version_id:v,target_key:k,...data},prefer:'resolution=merge-duplicates,missing=default,return=minimal'};
}
export function readOne(rows,k){
  if(!Array.isArray(rows)||rows.length>1||rows.some(r=>!r||typeof r!=='object'||Array.isArray(r)))throw Error('feedback rows');
  return rows.length?feedback(rows[0],k):null;
}

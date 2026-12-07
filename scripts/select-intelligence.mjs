// SI6 editorial selection v1 — deterministic, independent of personal annotation scores.
import { readFileSync, writeFileSync } from 'node:fs';
import { pathToFileURL } from 'node:url';

export const POLICY = Object.freeze({version:'si6-editorial-v1', minimumScore:7.5, limit:10, weights:Object.freeze({engineering_innovation:1/3,architecture_impact:1/3,data_completeness:1/3})});
const dims = ['engineering_innovation','architecture_impact','data_completeness'];
const nonempty = x => typeof x==='string' && x.trim().length>0;
const idValid = x => typeof x==='string' && /^[a-z][a-z0-9._:-]{2,127}$/.test(x);
const timestamp = x => typeof x==='string' && /T.*(?:Z|[+-]\d{2}:\d{2})$/.test(x) ? Date.parse(x) : NaN;
const cmp = (a,b) => a<b?-1:a>b?1:0;
const validScore = x => typeof x==='number' && Number.isFinite(x) && x>=1 && x<=10 && Math.abs(x*10-Math.round(x*10))<1e-8;
export function calculateScore(ratings) {
  if(!ratings || !dims.every(k=>validScore(ratings[k]))) throw Error('Every dimension requires a numeric 1–10 score (one decimal maximum)');
  const total_tenths=dims.reduce((n,k)=>n+Math.round(ratings[k]*10),0);
  return {total_tenths, score:total_tenths/30};
}
// Facts and source scope must already be verified by the research stage.
// This gate checks required evidence metadata; it cannot independently certify claims.
export function selectCandidates(input) {
  if(!input || !Array.isArray(input.candidates)) throw Error('candidates array required');
  const start=timestamp(input.window?.start),end=timestamp(input.window?.end);
  if(!Number.isFinite(start)||!Number.isFinite(end)||end-start!==86400000) throw Error('Exactly 24 elapsed hours with explicit timezones required');
  const toronto=new Intl.DateTimeFormat('en-CA',{timeZone:'America/Toronto',hour:'2-digit',minute:'2-digit',second:'2-digit',hourCycle:'h23'}).formatToParts(new Date(end));
  const hh=toronto.find(p=>p.type==='hour')?.value,mm=toronto.find(p=>p.type==='minute')?.value,ss=toronto.find(p=>p.type==='second')?.value;
  if(hh!=='10'||mm!=='00'||ss!=='00'||end%1000!==0) throw Error('Window must end at 10:00:00 Toronto');
  const selected=[], audit=[], eligible=[], seenIds=new Set();
  for(const c of input.candidates) {
    if(!idValid(c?.id)||!idValid(c?.event_id)||seenIds.has(c.id)) throw Error('Missing or duplicate candidate ID');
    seenIds.add(c.id);
    let score=null, total_tenths=null, reason=null;
    try {({score,total_tenths}=calculateScore(c.ratings));}catch{reason='invalid_or_missing_scores';}
    if(!reason&&!dims.every(k=>nonempty(c.rationale?.[k]))) reason='missing_score_rationale';
    if(!reason&&(!['essential','frontier','industry'].includes(c.category)||c.verified!==true||c.allowed_source!==true||c.material_novelty!==true||!Array.isArray(c.evidence_urls)||!c.evidence_urls.length||!c.evidence_urls.every(u=>typeof u==='string'&&/^https?:\/\/[^\s]+$/.test(u)))) reason='evidence_or_novelty_gate';
    if(!reason){
      const first=c.window_basis==='first_publication',update=c.window_basis==='material_update';
      const t=timestamp(first?c.published_at:c.updated_at);
      if(!(first||update)||!Number.isFinite(t)||t<=start||t>end||(update&&!nonempty(c.new_development))) reason='outside_or_unverified_window';
    }
    if(!reason && total_tenths<225) reason='below_7_5';
    if(reason) audit.push({id:c.id,event_id:c.event_id,score,total_tenths,status:'excluded',reason});
    else eligible.push({...c,score,total_tenths});
  }
  // Exact integer comparison: no threshold rounding. Tie-break by completeness,
  // architecture, innovation, then stable ASCII candidate ID (locale independent).
  eligible.sort((a,b)=>b.total_tenths-a.total_tenths||b.ratings.data_completeness-a.ratings.data_completeness||b.ratings.architecture_impact-a.ratings.architecture_impact||b.ratings.engineering_innovation-a.ratings.engineering_innovation||cmp(a.id,b.id));
  const events=new Set();
  for(const c of eligible){
    let reason=null;
    if(events.has(c.event_id)) reason='duplicate_event';
    else {events.add(c.event_id);if(selected.length>=POLICY.limit)reason='outside_top_10';}
    if(!reason) selected.push({...c,rank:selected.length+1});
    audit.push({id:c.id,event_id:c.event_id,score:c.score,total_tenths:c.total_tenths,status:reason?'excluded':'selected',reason});
  }
  return {policy:POLICY.version,window:input.window,candidate_count:input.candidates.length,selected_count:selected.length,shortfall:POLICY.limit-selected.length,selected,audit:audit.sort((a,b)=>cmp(a.id,b.id))};
}
if(process.argv[1] && import.meta.url===pathToFileURL(process.argv[1]).href){
  try {
    const [, , inputPath, outputPath]=process.argv;
    if(!inputPath||!outputPath)throw Error('Usage: node scripts/select-intelligence.mjs candidates.json selection.json');
    const result=selectCandidates(JSON.parse(readFileSync(inputPath,'utf8')));
    writeFileSync(outputPath,JSON.stringify(result,null,2)+'\n');
    console.log('Selected '+result.selected_count+'/10; shortfall '+result.shortfall);
  } catch(error){console.error(error.message);process.exitCode=1;}
}

// DEV-021B: staged pure review-phase rules; not a live scheduler or database authorization boundary.
// The existing 005/006 runner remains unchanged until coordinated migration and acceptance.
export function weeklyReviewWindow(effectiveWeek) {
  const d=new Date(effectiveWeek+'T00:00:00Z');
  if(typeof effectiveWeek!=='string'||!/^\d{4}-\d{2}-\d{2}$/.test(effectiveWeek)||!Number.isFinite(+d)||d.toISOString().slice(0,10)!==effectiveWeek||d.getUTCDay()!==1)throw Error('effective week must be Monday');
  const sunday=new Date(+d-86400000).toISOString().slice(0,10);
  const fmt=new Intl.DateTimeFormat('en-CA',{timeZone:'America/Toronto',year:'numeric',month:'2-digit',day:'2-digit',hour:'2-digit',minute:'2-digit',second:'2-digit',hourCycle:'h23'});
  function wall(date,time){
    const wanted=Date.parse(date+'T'+time+':00Z');
    let utc=wanted;
    for(let i=0;i<3;i++){
      const p=Object.fromEntries(fmt.formatToParts(new Date(utc)).map(x=>[x.type,x.value]));
      const actual=Date.parse(`${p.year}-${p.month}-${p.day}T${p.hour}:${p.minute}:${p.second}Z`);
      if(actual===wanted)return new Date(utc).toISOString();
      utc+=wanted-actual;
    }
    throw Error('cannot resolve Toronto wall time');
  }
  return {effective_week:effectiveWeek,cutoff:wall(sunday,'21:00'),review_cutoff:wall(effectiveWeek,'09:00'),publication_deadline:wall(effectiveWeek,'10:00')};
}

export function prepareProposalReview({effectiveWeek,now,proposal,changes}){
  const w=weeklyReviewWindow(effectiveWeek);
  const timestamp=x=>{if(typeof x!=='string'||!/^\d{4}-\d\d-\d\dT\d\d:\d\d:\d\d(?:\.\d{1,3})?(?:Z|[+-]\d\d:\d\d)$/.test(x)||!Number.isFinite(Date.parse(x)))throw Error('invalid timestamp');return Date.parse(x);};
  const t=timestamp(now),cut=timestamp(w.cutoff),review=timestamp(w.review_cutoff),deadline=timestamp(w.publication_deadline);
  const empty=action=>({action,window:w,ack_revision_ids:[],feedback:[]});
  if(t<review)return empty('wait');
  if(t>=deadline||proposal===null)return empty('fallback');
  const uuid=x=>typeof x==='string'&&/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/.test(x);
  if(!proposal||!uuid(proposal.analysis_id)||!uuid(proposal.strategy_id)||proposal.analysis_id===proposal.strategy_id||!Array.isArray(proposal.adjustment_keys)||proposal.adjustment_keys.length>10||new Set(proposal.adjustment_keys).size!==proposal.adjustment_keys.length||!proposal.adjustment_keys.every(x=>typeof x==='string'&&/^adj-[a-z0-9-]{1,80}$/.test(x)))throw Error('invalid proposal identity');
  const published=timestamp(proposal.published_at);
  if(published<cut||published>=review)return empty('fallback');
  if(!Array.isArray(changes)||changes.length>200)throw Error('review input bounds');
  const ids=new Set(),seqs=new Set(),selected=[];
  for(const c of changes){
    if(!c||!uuid(c.revision_id)||ids.has(c.revision_id)||!Number.isSafeInteger(c.sequence)||c.sequence<=0||seqs.has(c.sequence)||!['issue','article','analysis','strategy'].includes(c.kind)||typeof c.target_id!=='string'||!['upsert','delete'].includes(c.operation))throw Error('invalid revision');
    ids.add(c.revision_id);seqs.add(c.sequence);
    const when=timestamp(c.occurred_at);
    if(when<published||when>=review)continue;
    if(c.kind!=='analysis'&&c.kind!=='strategy')continue;
    const version=c.kind==='analysis'?proposal.analysis_id:proposal.strategy_id;
    if(!c.target_id.startsWith(version+'/'))continue;
    const key=c.target_id.slice(version.length+1);
    if(key!=='overall'&&(c.kind!=='strategy'||!proposal.adjustment_keys.includes(key)))throw Error('unknown current proposal target');
    const item={revision_id:c.revision_id,sequence:c.sequence,kind:c.kind,target_id:c.target_id,operation:c.operation};
    if(c.operation==='upsert'){
      if(!c.feedback||typeof c.feedback!=='object'||Array.isArray(c.feedback))throw Error('invalid review feedback');
      const {rating=null,disposition=null,evaluation=null}=c.feedback;
      if(rating!==null&&(!Number.isInteger(rating)||rating<1||rating>5)||disposition!==null&&!['support','revise','oppose'].includes(disposition)||evaluation!==null&&(typeof evaluation!=='string'||[...evaluation].length>20000)||rating===null&&disposition===null&&!evaluation?.trim())throw Error('invalid review feedback');
      item.feedback={rating,disposition,evaluation};
    }
    selected.push(item);
  }
  selected.sort((a,b)=>a.sequence-b.sequence);
  const latest=new Map();
  for(const c of selected)latest.set(c.kind+'/'+c.target_id,c);
  const feedback=[...latest.values()].filter(c=>c.operation==='upsert').sort((a,b)=>a.sequence-b.sequence);
  return {action:feedback.length?'revise':'reuse',window:w,ack_revision_ids:selected.map(c=>c.revision_id),feedback};
}

export async function resolveProposalReview({prepared,original,validateResult,analyze,clock}){
  if(!prepared||!['wait','fallback','reuse','revise'].includes(prepared.action)||typeof clock!=='function'||typeof validateResult!=='function')throw Error('invalid finalization');
  if(prepared.action==='wait'||prepared.action==='fallback')return {status:prepared.action};
  const deadline=Date.parse(prepared.window.publication_deadline),start=Date.parse(prepared.window.review_cutoff);
  const current=()=>{const t=Date.parse(clock());if(!Number.isFinite(t))throw Error('invalid clock');return t;};
  const fallback=()=>({status:'fallback'});
  if(!Number.isFinite(deadline)||!Number.isFinite(start)||current()<start||current()>=deadline)return fallback();
  try{
    const result=validateResult(original);
    const final=prepared.action==='revise'?validateResult(await analyze({proposal:result,feedback:prepared.feedback})):result;
    if(current()>=deadline)return fallback();
    // Candidate only. The storage transaction must recheck cutoff, pause, pin and ack.
    return {status:'candidate',result:final,ack_revision_ids:[...prepared.ack_revision_ids]};
  }catch{return fallback();}
}

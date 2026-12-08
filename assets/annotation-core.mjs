// DEV-018: pure validation and API request construction; no model calls or storage.
export const scoreFields = Object.freeze(['value_score','technical_depth_score','comprehension_score']);
export const assessmentFields = Object.freeze([...scoreFields,'note','evaluation']);
const idPattern=/^[a-z][a-z0-9._:-]{2,127}$/;
export const validId = x => typeof x==='string' && idPattern.test(x);
export function validDate(x) {
  if(typeof x!=='string'||!/^\d{4}-\d{2}-\d{2}$/.test(x))return false;
  const d=new Date(x+'T00:00:00Z'); return Number.isFinite(+d)&&d.toISOString().slice(0,10)===x;
}
const object=x=>x!==null&&typeof x==='object'&&!Array.isArray(x);
export function validateManifest(x) {
  if(!Array.isArray(x))throw Error('manifest');
  const seen=new Set();
  return x.map(r=>{
    if(!object(r)||!validDate(r.date)||seen.has(r.date)||r.path!=='reports/'+r.date+'.html'||typeof r.title!=='string'||!r.title.trim()||!Number.isInteger(r.count)||r.count<1||r.count>10)throw Error('manifest');
    seen.add(r.date); return {date:r.date,path:r.path,title:r.title,count:r.count};
  }).sort((a,b)=>b.date.localeCompare(a.date));
}
// Implements only the keywords used by the repository's pinned v1 JSON Schema.
// Unknown schema keywords fail closed, not silently ignored. Not a general JSON Schema library.
// Public evidence URLs are HTTP(S) only. Use a deliberately conservative,
// portable hostname subset in both native and hosted code-execution runtimes.
// This checks syntax, not actual source reachability or evidence authenticity.
export function publicEvidenceUrl(v) {
  if(typeof v!=='string'||/[\s\\\u0000-\u001f\u007f]/u.test(v)||/%(?![0-9a-f]{2})/i.test(v))return false;
  const m=/^https?:\/\/([^/?#:]+)(?::([0-9]{1,5}))?(?:[/?#].*)?$/i.exec(v);
  if(!m||m[1].length>253||m[2]!==undefined&&(+m[2]<1||+m[2]>65535))return false;
  const labels=m[1].split('.');
  if(labels.length<2||labels.some(x=>!/^[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?$/i.test(x)))return false;
  // Evidence is expected from named public domains, not ambiguous numeric hosts.
  return /[a-z]/i.test(labels.at(-1));
}
export function schemaValid(value,schema) {
  const known=new Set(['$schema','$defs','title','$ref','type','properties','required','additionalProperties','const','enum','format','minLength','pattern','minimum','maximum','minItems','uniqueItems','items','anyOf','allOf','if','then','else','multipleOf']);
  const inspect=s=>{
    if(!object(s)||Object.keys(s).some(k=>!known.has(k)))throw Error('unsupported schema');
    for(const k of ['properties','$defs'])if(s[k])Object.values(s[k]).forEach(inspect);
    for(const k of ['items','if','then','else'])if(s[k])inspect(s[k]);
    for(const k of ['anyOf','allOf'])if(s[k])s[k].forEach(inspect);
  };
  const eq=(a,b)=>JSON.stringify(a)===JSON.stringify(b);
  function test(v,s) {
    if(s.$ref){const m=/^#\/\$defs\/([a-z_]+)$/.exec(s.$ref);if(!m||!schema.$defs?.[m[1]])return false;if(!test(v,schema.$defs[m[1]]))return false;}
    if(s.type){
      const types={object:object(v),array:Array.isArray(v),string:typeof v==='string',integer:Number.isInteger(v),number:typeof v==='number'&&Number.isFinite(v),boolean:typeof v==='boolean',null:v===null};
      if(!types[s.type])return false;
    }
    if(Object.hasOwn(s,'const')&&!eq(v,s.const))return false;
    if(s.enum&&!s.enum.some(x=>eq(x,v)))return false;
    if(s.anyOf&&!s.anyOf.some(x=>test(v,x)))return false;
    if(s.allOf&&!s.allOf.every(x=>test(v,x)))return false;
    if(s.if){const branch=test(v,s.if)?s.then:s.else;if(branch&&!test(v,branch))return false;}
    if(object(v)){
      if(s.required?.some(k=>!Object.hasOwn(v,k)))return false;
      if(s.additionalProperties===false&&Object.keys(v).some(k=>!Object.hasOwn(s.properties||{},k)))return false;
      if(s.properties&&Object.entries(s.properties).some(([k,sub])=>Object.hasOwn(v,k)&&!test(v[k],sub)))return false;
    }
    if(Array.isArray(v)){
      if(s.minItems!==undefined&&v.length<s.minItems)return false;
      if(s.uniqueItems&&new Set(v.map(x=>JSON.stringify(x))).size!==v.length)return false;
      if(s.items&&!v.every(x=>test(x,s.items)))return false;
    }
    if(typeof v==='string'){
      if(s.minLength!==undefined&&[...v].length<s.minLength)return false;
      if(s.pattern&&!new RegExp(s.pattern,'u').test(v))return false;
      if(s.format==='date'&&!validDate(v))return false;
      if(s.format==='date-time'&&(!/^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}(?:\.\d+)?(?:Z|[+-]\d{2}:\d{2})$/i.test(v)||!validDate(v.slice(0,10))||!Number.isFinite(Date.parse(v))))return false;
      if(s.format==='uri'&&!publicEvidenceUrl(v))return false;
      if(s.format&&!['date','date-time','uri'].includes(s.format))return false;
    }
    if(typeof v==='number'){
      if(s.minimum!==undefined&&v<s.minimum)return false;
      if(s.maximum!==undefined&&v>s.maximum)return false;
      if(s.multipleOf!==undefined&&Math.abs(v/s.multipleOf-Math.round(v/s.multipleOf))>1e-8)return false;
    }
    return true;
  }
  try{inspect(schema);return test(value,schema)}catch{return false;}
}
export function validatedArticles(bundle,issue,schema) {
  if(!schemaValid(bundle,schema)||bundle.schema_version!=='1.0.0'||bundle.report_date!==issue.date||bundle.report.report_path!==issue.path||bundle.report.count!==issue.count)throw Error('bundle');
  const ids=new Set(),events=new Set(),sourceIds=new Set(bundle.sources.map(s=>s.id));
  if(sourceIds.size!==bundle.sources.length)throw Error('duplicate source');
  const formal=[];
  for(const a of bundle.articles){
    if(ids.has(a.id)||a.source_ids.some(id=>!sourceIds.has(id)))throw Error('duplicate or unresolved article');
    ids.add(a.id);
    if(a.category==='supplement')continue;
    if(events.has(a.event_id)||!a.source_ids.includes(a.qualifying_source_id)||!sourceIds.has(a.qualifying_source_id)||!a.editorial_score)throw Error('article references');
    const total=Object.values(a.editorial_score.ratings).reduce((sum,v)=>sum+Math.round(v*10),0);
    if(total!==a.editorial_score.total_tenths||total<225)throw Error('editorial score');
    events.add(a.event_id);formal.push(a);
  }
  if(formal.length!==issue.count||formal.some((a,i)=>a.editorial_score.rank!==i+1))throw Error('count or rank');
  return formal.map(a=>({id:a.id,title:a.title}));
}
export function cleanAssessment(row={}) {
  const out={};
  for(const k of scoreFields){const v=row[k]??null;if(v!==null&&(!Number.isInteger(v)||v<1||v>5))throw Error('score');out[k]=v;}
  for(const k of ['note','evaluation']){const v=row[k]??null;if(v!==null&&(typeof v!=='string'||[...v].length>20000))throw Error('text');out[k]=v?.trim()?v:null;}
  return out;
}
export const emptyAssessment=row=>Object.values(cleanAssessment(row)).every(x=>x===null);
const target=(type,id)=>{
  if(type==='issue'&&validDate(id))return ['si6_issue_assessments','report_date',id];
  if(type==='article'&&validId(id))return ['si6_annotations','article_id',id];
  if(type==='bookmark'&&validId(id))return ['si6_bookmarks','article_id',id];
  throw Error('target');
};
export function readRecord(type,id) {
  const [table,key,v]=target(type,id),fields=type==='bookmark'?'article_id':assessmentFields.join(',');
  return {path:'/rest/v1/'+table+'?'+key+'=eq.'+encodeURIComponent(v)+'&select='+fields,method:'GET'};
}
export function saveRecord(type,id,row) {
  const [table,key,v]=target(type,id);
  const body=type==='bookmark'?{[key]:v}:{[key]:v,...cleanAssessment(row)};
  return {path:'/rest/v1/'+table+'?on_conflict=owner_id%2C'+key,method:'POST',body,prefer:'resolution='+(type==='bookmark'?'ignore-duplicates':'merge-duplicates')+',missing=default,return=minimal'};
}
export function deleteRecord(type,id) {
  const [table,key,v]=target(type,id);
  return {path:'/rest/v1/'+table+'?'+key+'=eq.'+encodeURIComponent(v),method:'DELETE',prefer:'return=minimal'};
}
export function singleRecord(rows,type) {
  if(!Array.isArray(rows)||rows.length>1||rows.some(r=>!object(r)))throw Error('rows');
  return type==='bookmark'?rows.length===1:rows.length?cleanAssessment(rows[0]):null;
}

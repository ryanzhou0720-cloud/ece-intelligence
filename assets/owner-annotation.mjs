import {scoreFields,cleanAssessment,emptyAssessment,validateManifest,validatedArticles,readRecord,saveRecord,deleteRecord,singleRecord} from './annotation-core.mjs';

const labels=['情报价值','技术深度','个人理解'];
const hints=['对你有多少价值？','技术分析有多深入？','你理解了多少？'];
const text=(tag,value,cls)=>{const e=document.createElement(tag);if(value!=null)e.textContent=value;if(cls)e.className=cls;return e;};
function button(label,fn){const e=text('button',label);e.type='button';e.addEventListener('click',fn);return e;}
function option(label,value){const e=text('option',label);e.value=value;return e;}

// One instance per authenticated session. No token, owner UUID or private data in URL/storage.
export function mountAnnotation(root,api) {
  let active=true,generation=0,issues=[],articles=[],issue=null,target=null,loading=false,dirty=false,record=null,bookmarked=false;
  const publicAbort=new AbortController();
  const alive=g=>active&&generation===g;
  const main=text('div',null,'annotation');
  const title=text('h3','每日情报评价');
  const status=text('p','正在读取简报目录。','muted');status.setAttribute('role','status');
  const date=text('select');date.setAttribute('aria-label','简报日期');date.disabled=true;
  const link=text('a','阅读原文 ↗');link.target='_blank';link.rel='noopener noreferrer';link.hidden=true;
  const bundleStatus=text('p',null,'muted');
  const targets=text('select');targets.setAttribute('aria-label','评价对象');targets.disabled=true;
  const editor=text('section',null,'assessment-editor');editor.hidden=true;
  const summary=text('h4');
  const controls=scoreFields.map((k,i)=>{
    const field=text('label',labels[i]+' · '+hints[i]);
    const select=text('select');select.setAttribute('aria-label',labels[i]);select.append(option('未评分',''),...[1,2,3,4,5].map(n=>option(String(n)+' / 5',String(n))));
    field.append(select);return {field,select};
  });
  const makeArea=(label,placeholder)=>{const field=text('label',label),area=text('textarea');area.rows=3;area.maxLength=20000;area.placeholder=placeholder;field.append(area);return {field,area};};
  const evaluation=makeArea('每日反馈（可选）','例如希望补充具体的设计机制');
  const notice=text('p','所有评分和文字反馈均用于每周分析，可全部留空。目前自动分析尚未接通。','muted');
  const save=button('保存反馈',()=>void persist(false));
  const clear=button('删除本条反馈',()=>{if(confirm('删除此评价？收藏不受影响。'))void persist(true);});
  const mark=button('收藏文章',()=>void toggleBookmark());
  const exportBtn=button('导出当前评价（私人文件）',()=>exportCurrent());
  const actions=text('div',null,'annotation-actions');actions.append(save,clear,mark,exportBtn);
  editor.append(summary,...controls.map(c=>c.field),evaluation.field,notice,actions);
  main.append(title,date,link,status,bundleStatus,targets,editor);root.replaceChildren(main);
  const allInputs=[...controls.map(c=>c.select),evaluation.area];
  function refreshButtons(){
    date.disabled=loading||!issues.length;
    targets.disabled=loading||!issue;
    allInputs.forEach(x=>x.disabled=loading||!target);
    save.disabled=loading||!target;
    clear.disabled=loading||!target||!record||emptyAssessment({...record,note:null});
    mark.hidden=target?.type!=='article';
    mark.disabled=loading||target?.type!=='article';
    mark.textContent=bookmarked?'取消收藏':'收藏文章';
    exportBtn.disabled=loading||!target||!record||dirty;
  }
  function busy(flag){loading=flag;refreshButtons();}
  function showRecord(row){
    record=row;const v=cleanAssessment(row||{});
    controls.forEach((c,i)=>c.select.value=v[scoreFields[i]]===null?'':String(v[scoreFields[i]]));
    evaluation.area.value=v.evaluation||'';dirty=false;refreshButtons();
  }
  function values(){return cleanAssessment({...Object.fromEntries(controls.map((c,i)=>[scoreFields[i],c.select.value===''?null:Number(c.select.value)])),note:record?.note??null,evaluation:evaluation.area.value});}
  function mayLeave(){return !dirty||confirm('当前有未保存的评价，是否放弃修改？');}
  allInputs.forEach(e=>e.addEventListener('input',()=>{dirty=true;status.textContent='有未保存的修改。';refreshButtons();}));
  async function json(path){
    const r=await fetch(new URL(path,location.href),{cache:'no-store',credentials:'omit',redirect:'error',signal:AbortSignal.any([publicAbort.signal,AbortSignal.timeout(15000)])});
    if(r.status===404)return null;
    if(!r.ok)throw Error('public transport');
    return r.json();
  }
  async function loadIssue(value){
    const next=issues.find(x=>x.date===value);if(!next)return;
    const g=++generation;issue=next;target=null;articles=[];editor.hidden=true;showRecord(null);bookmarked=false;busy(true);status.textContent='正在读取本期评价。';bundleStatus.textContent='';
    date.value=next.date;link.href='../'+next.path;link.hidden=false;
    try{
      const b=await json('../intelligence/'+next.date+'.json');
      if(!alive(g))return;
      if(b===null)bundleStatus.textContent='历史 HTML 简报：支持整期评价，暂无结构化文章。';
      else{
        const schema=await json('../schemas/public-daily-v1.schema.json');
        if(!alive(g))return;
        try{articles=validatedArticles(b,next,schema);bundleStatus.textContent='可选择整期或单篇情报评价。';}
        catch{bundleStatus.textContent='结构化数据校验失败，仅开放整期评价。';}
      }
    }catch{if(!alive(g))return;bundleStatus.textContent='结构化数据读取失败，仅开放整期评价。';}
    if(!alive(g))return;
    targets.replaceChildren(option('整期简报 · '+next.title,'issue'),...articles.map(a=>option(a.title,a.id)));
    await loadTarget('issue');
  }
  async function loadTarget(value){
    const t=value==='issue'?{type:'issue',id:issue?.date,title:issue?.title}:articles.find(x=>x.id===value);
    if(!t||!issue)return;
    const g=++generation;target=value==='issue'?t:{...t,type:'article'};editor.hidden=true;showRecord(null);bookmarked=false;busy(true);
    targets.value=value;summary.textContent=target.title;status.textContent='正在读取私人记录。';
    try{
      const [row,bm]=await Promise.all([api(readRecord(target.type,target.id)),target.type==='article'?api(readRecord('bookmark',target.id)):Promise.resolve([])]);
      if(!alive(g))return;
      bookmarked=target.type==='article'&&singleRecord(bm,'bookmark');showRecord(singleRecord(row,target.type));editor.hidden=false;
      status.textContent=record?'已读取保存的评价。':'尚未评价，可选填写。';
    }catch{if(alive(g))status.textContent='私人记录读取失败。请检查迁移或网络后重试；不会覆盖已有评价。';}
    finally{if(alive(g))busy(false);}
  }
  date.addEventListener('change',()=>{if(!mayLeave()){date.value=issue.date;return;}void loadIssue(date.value);});
  targets.addEventListener('change',()=>{if(!mayLeave()){targets.value=target.type==='issue'?'issue':target.id;return;}void loadTarget(targets.value);});
  const retry=button('重新读取当前评价',()=>{if(!loading&&issue&&mayLeave())void loadIssue(issue.date);});main.insertBefore(retry,editor);
  async function persist(remove){
    if(loading||!target||!active||editor.hidden)return;
    const g=generation,t=target;
    let v;try{v=remove?(record?.note?cleanAssessment({note:record.note}):null):values();if(!remove&&emptyAssessment({...v,note:null})){status.textContent='评价为空；如需删除现有记录，请使用删除按钮。';return;}}catch{status.textContent='评分或文字长度不符合要求。';return;}
    busy(true);status.textContent='正在写入并核对记录。';
    try{
      await api(v===null?deleteRecord(t.type,t.id):saveRecord(t.type,t.id,v));
      if(!alive(g))return;
      const row=singleRecord(await api(readRecord(t.type,t.id)),t.type);
      if(!alive(g))return;
      if(v===null?row!==null:JSON.stringify(row)!==JSON.stringify(v))throw Error('readback');
      showRecord(row);status.textContent=remove?'已删除评价。':'已保存并核对评价。';
    }catch{if(alive(g))status.textContent='写入结果未确认，保留当前输入；重新读取可核实服务器状态。';}
    finally{if(alive(g))busy(false);}
  }
  async function toggleBookmark(){
    if(!active||loading||target?.type!=='article'||editor.hidden)return;
    const g=generation,id=target.id,next=!bookmarked;busy(true);
    try{
      await api(next?saveRecord('bookmark',id):deleteRecord('bookmark',id));
      if(!alive(g))return;
      const actual=singleRecord(await api(readRecord('bookmark',id)),'bookmark');
      if(!alive(g))return;
      if(actual!==next)throw Error('readback');
      bookmarked=actual;status.textContent=actual?'已收藏文章。':'已取消收藏。';
    }catch{if(alive(g))status.textContent='收藏状态未确认，请重新读取。';}
    finally{if(alive(g))busy(false);}
  }
  function exportCurrent(){
    if(!active||!record||dirty||!target)return;
    if(!confirm('导出含私人评价的本地文件？请勿上传公开仓库。'))return;
    const {note:legacyNote,...feedback}=record;
    const payload={report_date:issue.date,target_type:target.type,target_id:target.id,...feedback};
    const url=URL.createObjectURL(new Blob([JSON.stringify(payload,null,2)],{type:'application/json'}));
    const a=text('a');a.href=url;a.download='si6-private-assessment.json';a.click();setTimeout(()=>URL.revokeObjectURL(url),1000);
  }
  (async()=>{
    busy(true);try{
      const m=await json('../manifest.json');if(!active)return;
      issues=validateManifest(m);date.replaceChildren(...issues.map(x=>option(x.date+' · '+x.title,x.date)));
      if(!issues.length){status.textContent='暂无已发布简报。';busy(false);return;}
      await loadIssue(issues[0].date);
    }catch{if(active){status.textContent='简报目录读取失败，请重新登录后重试。';busy(false);}}
  })();
  return ()=>{
    active=false;generation++;publicAbort.abort();record=null;target=null;issue=null;articles=[];issues=[];dirty=false;
    allInputs.forEach(x=>x.value='');root.replaceChildren();
  };
}

import {outputs,targets,feedback,empty,listOutputs,listTargets,listFeedback,feedbackByTarget,readFeedback,writeFeedback,readOne} from './weekly-core.mjs';
const el=(tag,t,cls)=>{const e=document.createElement(tag);if(t!=null)e.textContent=t;if(cls)e.className=cls;return e;};
const btn=(t,fn)=>{const b=el('button',t);b.type='button';b.addEventListener('click',fn);return b;};
const opt=(t,v)=>{const o=el('option',t);o.value=v;return o;};
const states={ready:'已生成',proposed:'待启用',active:'已启用',superseded:'历史版本'};
export function mountWeekly(root,api,kind){
  let active=true,epoch=0,rows=[],current=null,dirty=false,busy=false,editors=[];
  const alive=g=>active&&g===epoch;
  const heading=el('h3',kind==='analysis'?'每周分析':'调整策略');
  const note=el('p','每周自动分析尚未接通。这里只显示数据库中真实存在的结果，不生成示例。','muted');
  const status=el('p','尚未读取。','muted');status.setAttribute('role','status');
  const select=el('select');select.setAttribute('aria-label',kind==='analysis'?'分析版本':'策略版本');
  const body=el('section');
  const reload=btn('刷新每周结果',()=>{if(!busy&&canLeave())void load();});
  root.replaceChildren(heading,note,status,select,reload,body);
  function canLeave(){return !busy&&(!dirty||confirm('放弃未保存的反馈？'));}
  function lock(flag){busy=flag;select.disabled=flag||!rows.length;reload.disabled=flag;editors.forEach(e=>e.controls.forEach(c=>c.disabled=flag||!e.loaded));}
  function clear(){editors.forEach(e=>e.area.value='');editors=[];body.replaceChildren();dirty=false;}
  async function load(){
    const g=++epoch;clear();current=null;rows=[];select.replaceChildren();lock(true);
    status.textContent='正在读取每周结果。';
    try{
      const all=outputs(await api(listOutputs(kind)));if(!alive(g))return;
      rows=all.filter(x=>x.kind===kind);
      select.replaceChildren(...rows.map((x,i)=>opt(x.week_start+' · '+states[x.status]+' · 版本 '+(x.version_id.slice(0,8)),String(i))));
      if(!rows.length){status.textContent=kind==='analysis'?'暂无每周分析结果。':'暂无调整策略。';lock(false);return;}
      await choose(0);
    }catch{if(alive(g)){status.textContent='每周结果读取失败，请检查 Migration 003 或网络。';lock(false);}}
  }
  async function choose(index){
    if(!rows[index])return;
    const g=++epoch;clear();current=rows[index];select.value=String(index);lock(true);
    status.textContent='正在读取版本及反馈。';
    try{
      const ts=targets(await api(listTargets(current.version_id)),current);if(!alive(g))return;
      const stored=await api(listFeedback(current.version_id));
      if(!alive(g))return;
      const values=feedbackByTarget(stored,ts);
      body.append(el('h4',current.week_start+' · '+states[current.status]),el('p',current.summary,'weekly-text'));
      if(current.coverage_note)body.append(el('p',current.coverage_note,'muted weekly-text'));
      ts.forEach((t,i)=>render(t,values[i],g,current.version_id));
      status.textContent='可选反馈会在下一次每周分析中处理，不需要审批策略。';
    }catch{if(alive(g)){clear();status.textContent='版本或反馈读取失败；不会覆盖已有记录。';}}
    finally{if(alive(g))lock(false);}
  }
  function render(t,initial,g,v){
    const overall=t.target_key==='overall';
    const card=el('section',null,'weekly-card');
    card.append(el('h4',overall?(kind==='analysis'?'评价本次分析（可选）':'评价整体策略（可选）'):t.label));
    if(t.detail)card.append(el('p',t.detail,'weekly-text'));
    const choice=el('select');
    choice.setAttribute('aria-label',overall?'整体评分':t.label+' · 意见');
    choice.append(opt('未评价',''),...(overall?[1,2,3,4,5].map(x=>opt(x+' / 5',String(x))):[['支持','support'],['需调整','revise'],['不支持','oppose']].map(([a,b])=>opt(a,b))));
    const area=el('textarea');area.rows=3;area.maxLength=20000;area.placeholder='可选补充反馈';area.setAttribute('aria-label',overall?'整体反馈':t.label+' · 反馈');
    const msg=el('p',initial?'已保存反馈。':'尚未反馈。','muted');msg.setAttribute('role','status');
    const editor={area,controls:[],loaded:true,dirty:false};editors.push(editor);
    function fill(row){choice.value=overall?(row?.rating??''):(row?.disposition??'');area.value=row?.evaluation??'';editor.dirty=false;dirty=editors.some(x=>x.dirty);}
    function changed(){editor.dirty=true;dirty=true;msg.textContent='有未保存的反馈。';}
    choice.addEventListener('change',changed);area.addEventListener('input',changed);
    async function save(remove){
      if(!alive(g)||busy)return;
      let data;try{data=feedback(remove?{}:{rating:overall&&choice.value?Number(choice.value):null,disposition:!overall&&choice.value?choice.value:null,evaluation:area.value},t.target_key);}catch{msg.textContent='输入无效。';return;}
      lock(true);msg.textContent='正在保存并核对。';
      try{
        await api(writeFeedback(v,t.target_key,data));if(!alive(g))return;
        const actual=readOne(await api(readFeedback(v,t.target_key)),t.target_key);if(!alive(g))return;
        if(empty(data)?actual!==null:JSON.stringify(data)!==JSON.stringify(actual))throw Error('readback');
        fill(actual);msg.textContent=actual?'已保存反馈。':'已清除反馈。';
      }catch{if(alive(g))msg.textContent='保存未确认，保留输入；请重新读取核实。';}
      finally{if(alive(g))lock(false);}
    }
    const submit=btn('保存可选反馈',()=>void save(false)),del=btn('清除反馈',()=>{if(confirm('清除这条反馈？'))void save(true);});
    editor.controls=[choice,area,submit,del];fill(initial);
    const actions=el('div',null,'annotation-actions');actions.append(submit,del);
    card.append(choice,area,msg,actions);body.append(card);
  }
  select.addEventListener('change',()=>{if(canLeave())void choose(Number(select.value));else select.value=String(rows.indexOf(current));});
  void load();
  return {dispose(){active=false;epoch++;clear();rows=[];current=null;root.replaceChildren();},canLeave};
}
export function mountWeeklyTabs(root,api,mountDaily){
  const nav=el('nav',null,'weekly-tabs'),daily=el('div'),weekly=el('div',null,'annotation');
  let selected='daily',mounted=null;
  const tabs=[['daily','每日反馈'],['analysis','每周分析'],['strategy','调整策略']];
  const buttons=tabs.map(([k,t])=>btn(t,()=>switchTo(k)));
  nav.append(...buttons);root.replaceChildren(nav,daily,weekly);weekly.hidden=true;
  const disposeDaily=mountDaily(daily,api);
  function switchTo(k){
    if(k===selected)return;
    if(mounted&&!mounted.canLeave())return;
    mounted?.dispose();mounted=null;selected=k;
    daily.hidden=k!=='daily';weekly.hidden=k==='daily';
    buttons.forEach((b,i)=>b.setAttribute('aria-pressed',String(tabs[i][0]===k)));
    if(k!=='daily')mounted=mountWeekly(weekly,api,k);
  }
  buttons[0].setAttribute('aria-pressed','true');
  return ()=>{mounted?.dispose();disposeDaily();root.replaceChildren();};
}

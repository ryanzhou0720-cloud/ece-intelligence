import {orderWeeklyOutputs,targets,feedback,empty,listOutputs,listTargets,listFeedback,feedbackByTarget,readFeedback,writeFeedback,readOne} from './weekly-core.mjs';
const el=(tag,t,cls)=>{const e=document.createElement(tag);if(t!=null)e.textContent=t;if(cls)e.className=cls;return e;};
const btn=(t,fn)=>{const b=el('button',t);b.type='button';b.addEventListener('click',fn);return b;};
const opt=(t,v)=>{const o=el('option',t);o.value=v;return o;};
const rpc=(name,body={})=>({path:'/rest/v1/rpc/'+name,method:'POST',body});
const states={ready:'已生成',proposed:'待启用',active:'已生效版本',superseded:'历史版本'};
export function mountWeekly(root,api,kind){
  let active=true,epoch=0,rows=[],current=null,dirty=false,busy=false,editors=[];
  const alive=g=>active&&g===epoch;
  const heading=el('h3',kind==='analysis'?'每周分析':'调整策略');
  const note=el('p','这里只显示实际生成的结果；周一09:00前对当前待启用方案的反馈可进入本周定稿，其余反馈进入下一次分析。','muted');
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
      const all=orderWeeklyOutputs(await api(listOutputs(kind)),kind);if(!alive(g))return;
      rows=all;
      select.replaceChildren(...rows.map((x,i)=>opt(x.week_start+' · '+states[x.status]+' · 版本 '+(x.version_id.slice(0,8)),String(i))));
      if(!rows.length){status.textContent=kind==='analysis'?'暂无每周分析结果。':'暂无调整策略。';lock(false);return;}
      await choose(0);
    }catch{if(alive(g)){status.textContent='每周结果读取失败，请检查连接或服务状态。';lock(false);}}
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
      if(kind==='strategy'){
        const p=await api(rpc('si6_owner_strategy_policy',{p_version:current.version_id}));if(!alive(g))return;
        if(p){
          const names={digital_design:'数字设计',computer_architecture:'计算机体系结构',memory:'存储',interconnect:'互连',eda:'EDA',physical_design:'物理设计',process:'工艺',packaging:'封装',ai_hardware:'AI 硬件',hardware_security:'硬件安全',industry:'产业'};
          const fields={technical_detail:'技术分析深度',prerequisite_explanations:'基础知识解释',engineering_tradeoffs:'工程取舍',quantitative_evidence:'定量证据',verification_focus:'事实核查'};
          if(Object.keys(p).length!==6||!Array.isArray(p.priority_topics)||p.priority_topics.length>4||new Set(p.priority_topics).size!==p.priority_topics.length||p.priority_topics.some(x=>!Object.hasOwn(names,x))||Object.keys(fields).some(k=>!['standard','more'].includes(p[k])))throw Error('policy display');
          const section=el('section',null,'weekly-card');
          section.append(el('h4','实际结构化策略'),el('p','关注优先级：'+(p.priority_topics.map(x=>names[x]).join('、')||'无额外优先领域')));
          for(const [k,label] of Object.entries(fields))section.append(el('p',label+'：'+(p[k]==='more'?'加强':'标准')));
          body.append(section);
        }
      }
      ts.forEach((t,i)=>render(t,values[i],g,current.version_id));
      status.textContent='可选反馈按周日分析及周一审阅截止时间处理，不需要审批策略。';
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
  const control=el('section',null,'weekly-card');
  const controlStatus=el('p','正在读取自动调整状态。','muted');
  let alive=true,paused=null,changing=false;
  const toggle=btn('暂停自动调整',()=>void changePause());
  toggle.disabled=true;
  control.append(controlStatus,toggle);
  async function readPause(){
    const v=await api(rpc('si6_adaptation_status'));
    if(typeof v!=='boolean')throw Error('pause state');
    return v;
  }
  function showPause(v){paused=v;controlStatus.textContent=v?'自动调整已暂停；每日简报使用标准策略。':'自动调整已允许；实际执行取决于已配置的任务。';toggle.textContent=v?'允许自动调整':'暂停自动调整';toggle.disabled=changing;}
  async function changePause(){
    if(!alive||changing||paused===null)return;
    const desired=!paused;
    if(!confirm(desired?'允许已配置的自动任务进行策略调整？此操作不会创建定时任务。':'暂停自动调整？每日简报将使用标准策略。'))return;
    changing=true;toggle.disabled=true;
    try{
      const v=await api(rpc('si6_set_adaptation_paused',{p_paused:desired}));if(!alive)return;
      const actual=await readPause();if(!alive)return;
      if(v!==desired||actual!==desired)throw Error('readback');
      changing=false;showPause(actual);
    }catch{if(alive){changing=false;paused=null;controlStatus.textContent='自动调整状态未确认，请重新登录核实。';toggle.disabled=true;}}
  }
  nav.append(...buttons);root.replaceChildren(nav,control,daily,weekly);weekly.hidden=true;
  void readPause().then(v=>{if(alive)showPause(v);}).catch(()=>{if(alive)controlStatus.textContent='自动调整状态暂不可用，请检查 Migration 006。';});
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
  return ()=>{alive=false;mounted?.dispose();disposeDaily();root.replaceChildren();};
}

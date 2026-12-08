// Browser regression against synthetic HTTP responses; not live Supabase acceptance.
import assert from 'node:assert/strict';
import {chromium} from 'playwright-core';
const browser=await chromium.launch({headless:true,executablePath:process.env.CHROME_PATH,args:['--no-sandbox']});
const context=await browser.newContext();
const page=await context.newPage();
const root='http://127.0.0.1:8000';
const records=new Map(), bookmarks=new Set();
const versions=['00000000-0000-4000-8000-000000000011','00000000-0000-4000-8000-000000000012','00000000-0000-4000-8000-000000000013'];
const weeklyRows=new Map();let weeklyReady=false,paused=true;
let privateCalls=0, deny=false, structured=false, blockRead=false, releaseRead=null, heldRead=false;
const article={id:'a-browser-test',event_id:'event-browser-test',category:'frontier',title:'Synthetic browser article',event_date:null,event_date_note:null,source_ids:['s-browser-test'],qualifying_source_id:'s-browser-test',technology_ids:[],entity_ids:[],metrics:[],facts:'test',analysis:'test',conclusion:'test',confidence:'medium',confidence_reason:'test',connections:[],new_development:null,editorial_score:{policy:'si6-editorial-v1',ratings:{engineering_innovation:8,architecture_impact:8,data_completeness:8},rationale:{engineering_innovation:'test',architecture_impact:'test',data_completeness:'test'},total_tenths:240,rank:1}};
const fixture={schema_version:'1.0.0',report_date:'2026-12-07',window:{start:'2026-12-06T10:00:00-05:00',end:'2026-12-07T10:00:00-05:00',timezone:'America/Toronto'},report:{title:'Synthetic',summary:'test',watch_indicators:[],report_path:'reports/2026-12-07.html',count:1,tags:[]},sources:[{id:'s-browser-test',title:'Synthetic',original_title:null,publisher:'test',author:null,url:'https://example.com',published_at:'2026-12-07T08:00:00-05:00',published_date:'2026-12-07',updated_at:null,kind:'primary',window_basis:'first_publication',verification_note:'synthetic'}],articles:[article],graph_delta:{nodes:[],edges:[]},radar_delta:[],synthesis:{themes:[],historical_context:null,public_outlooks:[],research_topics:[]}};
await page.route('**/owner/config.json',r=>r.fulfill({json:{enabled:true,supabaseUrl:'https://synthetic.supabase.co',publishableKey:'sb_publishable_synthetic'}}));
await page.route('**/manifest.json',r=>structured?r.fulfill({json:[{date:'2026-12-07',path:'reports/2026-12-07.html',title:'Synthetic issue',count:1}]}):r.continue());
await page.route('**/intelligence/2026-12-07.json',r=>structured?r.fulfill({json:fixture}):r.fulfill({status:404,body:'not found'}));
await page.route('https://synthetic.supabase.co/**',async r=>{
  const q=r.request(),u=new URL(q.url()),method=q.method();
  const headers={'access-control-allow-origin':root,'access-control-allow-headers':'authorization,apikey,content-type,prefer','access-control-allow-methods':'GET,POST,DELETE,OPTIONS'};
  const reply=(status,json)=>r.fulfill({status,headers,...(json===undefined?{}:{json})});
  if(method==='OPTIONS')return reply(204);
  if(u.pathname==='/functions/v1/si6-login')return reply(200,{access_token:'synthetic-token',expires_in:3600});
  if(u.pathname==='/rest/v1/rpc/si6_is_owner')return reply(200,true);
  if(u.pathname==='/auth/v1/logout')return reply(204);
  privateCalls++;
  assert.equal(q.headers().authorization,'Bearer synthetic-token');
  if(deny)return reply(401,{message:'synthetic denial'});
  if(u.pathname==='/rest/v1/rpc/si6_adaptation_status')return reply(200,paused);
  if(u.pathname==='/rest/v1/rpc/si6_set_adaptation_paused'){paused=q.postDataJSON().p_paused;return reply(200,paused);}
  if(u.pathname==='/rest/v1/rpc/si6_owner_strategy_policy')return reply(200,{priority_topics:['eda'],technical_detail:'more',prerequisite_explanations:'standard',engineering_tradeoffs:'standard',quantitative_evidence:'standard',verification_focus:'standard'});
  const table=u.pathname.split('/').pop();
  if(table.startsWith('si6_weekly_')){
    if(table==='si6_weekly_outputs'){
      assert.equal(method,'GET');const kind=u.searchParams.get('kind').slice(3);
      const all=[{version_id:versions[0],kind:'analysis',week_start:'2026-12-07',status:'ready',summary:'Synthetic analysis'},{version_id:versions[1],kind:'strategy',week_start:'2026-12-14',status:'active',summary:'Synthetic strategy'},{version_id:versions[2],kind:'strategy',week_start:'2026-12-14',status:'superseded',summary:'Synthetic previous strategy'}];
      return reply(200,weeklyReady?all.filter(x=>x.kind===kind):[]);
    }
    if(table==='si6_weekly_targets'){
      assert.equal(method,'GET');const v=u.searchParams.get('version_id').slice(3),kind=v===versions[0]?'analysis':'strategy';
      const t={version_id:v,kind,target_key:'overall',label:'overall',position:0};
      return reply(200,v===versions[1]?[t,{...t,target_key:'adj-test',label:'Synthetic adjustment',position:1}]:[t]);
    }
    if(table==='si6_weekly_feedback'){
      if(method==='POST'){const b=q.postDataJSON();const k=b.version_id+'/'+b.target_key;assert(!Object.hasOwn(b,'owner_id'));weeklyRows.set(k,{target_key:b.target_key,rating:b.rating,evaluation:b.evaluation,disposition:b.disposition});return reply(201);}
      const v=u.searchParams.get('version_id').slice(3),k=u.searchParams.get('target_key')?.slice(3);
      if(method==='DELETE'){weeklyRows.delete(v+'/'+k);return reply(204);}
      return reply(200,[...weeklyRows.entries()].filter(([id])=>id.startsWith(v+'/')&&(!k||id===v+'/'+k)).map(([,r])=>r));
    }
  }
  const key=table==='si6_issue_assessments'?'report_date':'article_id';
  assert(['si6_issue_assessments','si6_annotations','si6_bookmarks'].includes(table));
  if(method==='GET'){
    const id=u.searchParams.get(key).slice(3),k=table+'/'+id;
    if(blockRead){heldRead=true;await new Promise(resolve=>releaseRead=resolve);}
    const result=table==='si6_bookmarks'?(bookmarks.has(id)?[{article_id:id}]:[]):records.has(k)?[records.get(k)]:[];
    try{return await reply(200,result);}catch{return;}
  }
  if(method==='POST'){
    const body=q.postDataJSON();assert(!Object.hasOwn(body,'owner_id'));const id=body[key];
    if(table==='si6_bookmarks')bookmarks.add(id);else{delete body[key];records.set(table+'/'+id,body);}
    return reply(201);
  }
  if(method==='DELETE'){
    const id=u.searchParams.get(key).slice(3);if(table==='si6_bookmarks')bookmarks.delete(id);else records.delete(table+'/'+id);
    return reply(204);
  }
  return reply(400);
});
page.on('dialog',d=>d.accept());
const login=async (bureau,expectLock=false)=>{
  await page.goto(root+'/owner/index.html?bureau='+bureau);
  await page.locator('#password').waitFor({state:'visible'});
  await page.locator('#password').fill('synthetic');
  await page.locator('#submit').click();
  if(expectLock){await waitText('私人数据访问授权已失效，请重新登录。');}
  else await page.locator('#workspace').waitFor({state:'visible'});
};
const waitText=t=>page.getByText(t,{exact:true}).waitFor({state:'visible'});
const save=()=>page.getByRole('button',{name:'保存反馈',exact:true}).click();
const logout=async()=>{await page.locator('#logout').click();await page.locator('#login').waitFor({state:'visible'});assert.equal(await page.locator('#annotation-root').textContent(),'');};
try{
  await login('prediction');assert.equal(privateCalls,0);await logout();
  await login('review');assert.equal(privateCalls,0);await logout();
  await login('annotation');
  await waitText('尚未评价，可选填写。');
  await waitText('历史 HTML 简报：支持整期评价，暂无结构化文章。');
  await waitText('自动调整已暂停；每日简报使用标准策略。');
  await page.getByRole('button',{name:'允许自动调整',exact:true}).click();await waitText('自动调整已允许；实际执行取决于已配置的任务。');
  await page.getByRole('button',{name:'暂停自动调整',exact:true}).click();await waitText('自动调整已暂停；每日简报使用标准策略。');
  await page.getByLabel('情报价值',{exact:true}).selectOption('4');
  await page.getByLabel('每日反馈（可选）').fill('synthetic weekly');
  assert.equal(await page.locator('#annotation-root textarea').count(),1);
  await save();await waitText('已保存并核对评价。');
  await logout();await login('annotation');await waitText('已读取保存的评价。');
  assert.equal(await page.getByLabel('情报价值',{exact:true}).inputValue(),'4');
  assert.equal(await page.getByLabel('技术深度',{exact:true}).inputValue(),'');
  assert.equal(await page.getByLabel('每日反馈（可选）').inputValue(),'synthetic weekly');
  await page.getByLabel('情报价值',{exact:true}).selectOption('');
  await save();await waitText('已保存并核对评价。');
  await page.getByRole('button',{name:'删除本条反馈'}).click();await waitText('已删除评价。');
  await logout();
  structured=true;await login('annotation');await waitText('可选择整期或单篇情报评价。');await waitText('尚未评价，可选填写。');
  await page.getByLabel('评价对象').selectOption(article.id);await waitText('尚未评价，可选填写。');
  await page.getByRole('button',{name:'收藏文章',exact:true}).click();await waitText('已收藏文章。');
  await page.getByLabel('技术深度',{exact:true}).selectOption('5');await save();await waitText('已保存并核对评价。');
  await page.getByRole('button',{name:'删除本条反馈'}).click();await waitText('已删除评价。');
  assert(bookmarks.has(article.id));await page.getByRole('button',{name:'取消收藏',exact:true}).click();await waitText('已取消收藏。');
  await page.getByRole('button',{name:'每周分析',exact:true}).click();await waitText('暂无每周分析结果。');
  weeklyReady=true;await page.getByRole('button',{name:'刷新每周结果'}).click();await waitText('Synthetic analysis');
  await page.getByLabel('整体反馈').fill('synthetic correction');
  await page.getByRole('button',{name:'保存可选反馈'}).click();await waitText('已保存反馈。');
  await page.getByRole('button',{name:'调整策略',exact:true}).click();await waitText('Synthetic strategy');await waitText('实际结构化策略');await waitText('技术分析深度：加强');
  await page.getByLabel('Synthetic adjustment · 意见').selectOption('revise');
  const adjustment=page.locator('.weekly-card').filter({hasText:'Synthetic adjustment'});
  await adjustment.getByRole('button',{name:'保存可选反馈'}).click();await adjustment.getByText('已保存反馈。',{exact:true}).waitFor();
  await page.getByLabel('策略版本').selectOption('1');await waitText('Synthetic previous strategy');
  assert.equal(await page.getByLabel('整体评分').inputValue(),'');
  await page.getByLabel('策略版本').selectOption('0');await waitText('Synthetic strategy');
  assert.equal(await page.getByLabel('Synthetic adjustment · 意见').inputValue(),'revise');
  await adjustment.getByRole('button',{name:'清除反馈'}).click();await adjustment.getByText('已清除反馈。',{exact:true}).waitFor();
  await page.getByRole('button',{name:'每周分析',exact:true}).click();await waitText('Synthetic analysis');
  assert.equal(await page.getByLabel('整体反馈').inputValue(),'synthetic correction');
  await logout();await login('annotation');await waitText('尚未评价，可选填写。');
  console.log('DEV019_BROWSER_PASS: empty outputs, optional analysis comment, adjustment feedback, version isolation, clear, logout');
  blockRead=true;await page.getByLabel('评价对象').selectOption(article.id);
  await page.waitForFunction(()=>document.querySelector('#annotation-root [role=status]')?.textContent==='正在读取私人记录。');
  for(let i=0;i<100&&!heldRead;i++)await new Promise(r=>setTimeout(r,20));assert(heldRead);
  await logout();releaseRead?.();blockRead=false;await page.waitForTimeout(150);assert.equal(await page.locator('#annotation-root').textContent(),'');
  deny=true;await login('annotation',true);await page.locator('#login').waitFor({state:'visible'});assert.equal(await page.locator('#annotation-root').textContent(),'');
  console.log('DEV018_BROWSER_PASS: separate department gates, legacy/structured mode, save/readback/clear/delete, bookmarks, logout/stale response and auth rejection');
}finally{releaseRead?.();await browser.close();}

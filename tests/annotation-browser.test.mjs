// Browser regression against synthetic HTTP responses; not live Supabase acceptance.
import assert from 'node:assert/strict';
import {chromium} from 'playwright-core';
const browser=await chromium.launch({headless:true,executablePath:process.env.CHROME_PATH,args:['--no-sandbox']});
const context=await browser.newContext();
const page=await context.newPage();
const root='http://127.0.0.1:8000';
const records=new Map(), bookmarks=new Set();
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
  const table=u.pathname.split('/').pop(),key=table==='si6_issue_assessments'?'report_date':'article_id';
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
const login=async bureau=>{
  await page.goto(root+'/owner/index.html?bureau='+bureau);
  await page.locator('#password').waitFor({state:'visible'});
  await page.locator('#password').fill('synthetic');
  await page.locator('#submit').click();
  await page.locator('#workspace').waitFor({state:'visible'});
};
const waitText=t=>page.getByText(t,{exact:true}).waitFor({state:'visible'});
const save=()=>page.getByRole('button',{name:'保存评价',exact:true}).click();
const logout=async()=>{await page.locator('#logout').click();await page.locator('#login').waitFor({state:'visible'});assert.equal(await page.locator('#annotation-root').textContent(),'');};
try{
  await login('prediction');assert.equal(privateCalls,0);await logout();
  await login('review');assert.equal(privateCalls,0);await logout();
  await login('annotation');
  await waitText('尚未评价，可选填写。');
  await waitText('历史 HTML 简报：支持整期评价，暂无结构化文章。');
  await page.getByLabel('情报价值',{exact:true}).selectOption('4');
  await page.getByLabel('每日评价（可选，供每周自动分析）').fill('synthetic weekly');
  await page.getByLabel('私人批注（可选，不进入每周分析）').fill('synthetic private');
  await save();await waitText('已保存并核对评价。');
  await logout();await login('annotation');await waitText('已读取保存的评价。');
  assert.equal(await page.getByLabel('情报价值',{exact:true}).inputValue(),'4');
  assert.equal(await page.getByLabel('技术深度',{exact:true}).inputValue(),'');
  assert.equal(await page.getByLabel('私人批注（可选，不进入每周分析）').inputValue(),'synthetic private');
  await page.getByLabel('情报价值',{exact:true}).selectOption('');
  await save();await waitText('已保存并核对评价。');
  await page.getByRole('button',{name:'删除本条评价'}).click();await waitText('已删除评价。');
  await logout();
  structured=true;await login('annotation');await waitText('可选择整期或单篇情报评价。');await waitText('尚未评价，可选填写。');
  await page.getByLabel('评价对象').selectOption(article.id);await waitText('尚未评价，可选填写。');
  await page.getByRole('button',{name:'收藏文章',exact:true}).click();await waitText('已收藏文章。');
  await page.getByLabel('技术深度',{exact:true}).selectOption('5');await save();await waitText('已保存并核对评价。');
  await page.getByRole('button',{name:'删除本条评价'}).click();await waitText('已删除评价。');
  assert(bookmarks.has(article.id));await page.getByRole('button',{name:'取消收藏',exact:true}).click();await waitText('已取消收藏。');
  blockRead=true;await page.getByLabel('评价对象').selectOption('issue');
  await page.waitForFunction(()=>document.querySelector('#annotation-root [role=status]')?.textContent==='正在读取私人记录。');
  for(let i=0;i<100&&!heldRead;i++)await new Promise(r=>setTimeout(r,20));assert(heldRead);
  await logout();releaseRead?.();blockRead=false;await page.waitForTimeout(150);assert.equal(await page.locator('#annotation-root').textContent(),'');
  deny=true;await login('annotation');await page.locator('#login').waitFor({state:'visible'});assert.equal(await page.locator('#annotation-root').textContent(),'');
  console.log('DEV018_BROWSER_PASS: separate department gates, legacy/structured mode, save/readback/clear/delete, bookmarks, logout/stale response and auth rejection');
}finally{releaseRead?.();await browser.close();}

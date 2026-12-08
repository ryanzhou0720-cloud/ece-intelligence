// Runtime-neutral HTTPS RPC transport; credentials must come from an approved secret store.
// No file writes, logs, admin/service-role keys, browser storage or automatic scheduling.
const names={weekly:new Set(['si6_machine_weekly_begin','si6_machine_weekly_input','si6_machine_weekly_publish','si6_machine_weekly_skip','si6_machine_weekly_abandon','si6_machine_weekly_review_begin','si6_machine_weekly_finalize']),daily:new Set(['si6_machine_daily_policy'])};
function check(x,msg){if(!x)throw Error(msg);}
export async function createMachineSession({supabaseUrl,publishableKey,scope,getCredentials,fetchImpl=fetch}){
  check(typeof supabaseUrl==='string'&&/^https:\/\/[a-z0-9]+\.supabase\.co$/.test(supabaseUrl),'invalid Supabase origin');
  check(typeof publishableKey==='string'&&/^sb_publishable_[A-Za-z0-9_-]+$/.test(publishableKey),'publishable key required');
  check(Object.hasOwn(names,scope)&&typeof getCredentials==='function','machine scope or credentials missing');
  let token=null,expires=0,closed=false;
  async function request(path,body,auth=false){
    if(auth)check(!closed&&token&&Date.now()<expires,'machine session expired');
    let response;
    try{
      response=await fetchImpl(supabaseUrl+path,{method:'POST',headers:{apikey:publishableKey,'Content-Type':'application/json',...(auth?{Authorization:'Bearer '+token}:{})},body:JSON.stringify(body),credentials:'omit',cache:'no-store',redirect:'error',referrerPolicy:'no-referrer',signal:AbortSignal.timeout(30000)});
    }catch{throw Error('machine HTTPS transport failed');}
    if(!response.ok)throw Error('machine HTTPS rejected ('+response.status+')');
    if(response.status===204)return null;
    const text=await response.text();
    check(text.length<=1000000,'machine response overflow');
    try{return text?JSON.parse(text):null;}catch{throw Error('machine response invalid');}
  }
  // The password is never included in thrown diagnostics; no refresh token retained.
  let credentials;
  try{
    credentials=await getCredentials();
    check(typeof credentials?.email==='string'&&typeof credentials?.password==='string'&&credentials.password.length>=16,'machine credentials invalid');
    const session=await request('/auth/v1/token?grant_type=password',{email:credentials.email,password:credentials.password});
    check(typeof session?.access_token==='string'&&Number.isFinite(session.expires_in)&&session.expires_in>0,'machine auth failed');
    token=session.access_token;expires=Date.now()+Math.min(session.expires_in,3600)*1000;
  }finally{credentials=null;}
  return {
    async rpc(name,args={}){
      check(names[scope].has(name),'machine RPC out of scope');
      return request('/rest/v1/rpc/'+name,args,true);
    },
    async close(){
      if(closed)return;
      try{if(token&&Date.now()<expires)await request('/auth/v1/logout?scope=local',{},true);}finally{closed=true;token=null;expires=0;}
    }
  };
}

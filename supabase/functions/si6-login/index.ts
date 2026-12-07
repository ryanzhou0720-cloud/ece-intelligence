// Public login endpoint only. No service-role key, no database bypass.
// Supabase Auth verifies the password; owner RPC verifies authorization.
const origins = new Set(['https://ryanzhou0720-cloud.github.io','http://localhost:8000','http://127.0.0.1:8000']);
Deno.serve(async (req) => {
  const origin = req.headers.get('origin') || '';
  const headers = new Headers({'Content-Type':'application/json','Cache-Control':'no-store','Vary':'Origin',
    'Access-Control-Allow-Methods':'POST, OPTIONS','Access-Control-Allow-Headers':'apikey, content-type, authorization, x-client-info'});
  if (origins.has(origin)) headers.set('Access-Control-Allow-Origin',origin);
  const reply = (status, body) => new Response(JSON.stringify(body), {status,headers});
  headers.set('X-SI6-Version','2');
  headers.set('Access-Control-Expose-Headers','X-SI6-Version');
  const fail = (status, error, stage) => {
    console.warn(JSON.stringify({event:'si6_login_rejected',stage,status}));
    return reply(status,{error,stage});
  };
  if (origin && !origins.has(origin)) return reply(403,{error:'access denied'});
  if (req.method === 'OPTIONS') return new Response(null,{status:204,headers});
  if (req.method !== 'POST') return reply(405,{error:'method not allowed'});
  const url = Deno.env.get('SUPABASE_URL')?.trim().replace(/\/$/,'');
  // Use the platform-provisioned default public key, avoiding manual copies.
  let defaultKey = '';
  try { defaultKey = JSON.parse(Deno.env.get('SUPABASE_PUBLISHABLE_KEYS') || '{}').default || ''; } catch {}
  const key = (defaultKey || Deno.env.get('SI6_PUBLISHABLE_KEY') || '').trim();
  const email = Deno.env.get('SI6_OWNER_EMAIL')?.trim().toLowerCase();
  if (!url || !/^https:\/\/[a-z0-9]+\.supabase\.co$/.test(url) ||
      !/^sb_publishable_[A-Za-z0-9_-]+$/.test(key) || !email)
    return fail(503,'login unavailable','configuration');
  try {
    if (!req.headers.get('content-type')?.toLowerCase().startsWith('application/json')) return reply(400,{error:'invalid request'});
    // Bound the body size even when Content-Length is absent.
    const reader = req.body?.getReader();
    if (!reader) return reply(400,{error:'invalid request'});
    const decoder = new TextDecoder(); let raw = '', size = 0;
    while (true) {
      const {done,value}=await reader.read(); if(done) break;
      size+=value.byteLength; if(size>4096){await reader.cancel();return reply(413,{error:'invalid request'});}
      raw+=decoder.decode(value,{stream:true});
    }
    raw+=decoder.decode();
    const data=JSON.parse(raw);
    if (typeof data?.password !== 'string' || !data.password || data.password.length>1024 || Object.keys(data).length!==1) return reply(400,{error:'invalid request'});
    const auth=await fetch(url+'/auth/v1/token?grant_type=password',{
      method:'POST',headers:{apikey:key,'Content-Type':'application/json'},
      body:JSON.stringify({email,password:data.password}),signal:AbortSignal.timeout(10000),redirect:'error'
    });
    if(auth.status===429) return fail(429,'try again later','auth_rate_limit');
    if(!auth.ok) {
      // Log only HTTP status and allowlisted provider error codes, never request data.
      const detail = await auth.json().catch(()=>null);
      const code = detail?.error_code || detail?.code;
      const allowed = ['invalid_credentials','email_not_confirmed','email_provider_disabled','user_banned','captcha_failed','validation_failed'];
      console.warn(JSON.stringify({event:'si6_auth_upstream',status:auth.status,code:allowed.includes(code)?code:'other'}));
      return fail(auth.status>=500?503:401,'login denied','auth');
    }
    const session=await auth.json();
    if(typeof session.access_token!=='string'||!Number.isFinite(session.expires_in)||session.expires_in<=0) return reply(503,{error:'login unavailable'});
    const check=await fetch(url+'/rest/v1/rpc/si6_is_owner',{
      method:'POST',headers:{apikey:key,Authorization:'Bearer '+session.access_token,'Content-Type':'application/json'},
      body:'{}',signal:AbortSignal.timeout(10000),redirect:'error'
    });
    if(!check.ok || await check.json()!==true) return fail(403,'login denied','owner_check');
    // Never return user metadata, email, refresh token or upstream errors.
    return reply(200,{access_token:session.access_token,expires_in:session.expires_in});
  } catch {return fail(400,'login request failed','request_or_network');}
});

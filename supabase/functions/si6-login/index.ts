// Public login endpoint only. No service-role key, no database bypass.
// Supabase Auth verifies the password; owner RPC verifies authorization.
const origins = new Set(['https://ryanzhou0720-cloud.github.io','http://localhost:8000','http://127.0.0.1:8000']);
Deno.serve(async (req) => {
  const origin = req.headers.get('origin') || '';
  const headers = new Headers({'Content-Type':'application/json','Cache-Control':'no-store','Vary':'Origin',
    'Access-Control-Allow-Methods':'POST, OPTIONS','Access-Control-Allow-Headers':'apikey, content-type, authorization, x-client-info'});
  if (origins.has(origin)) headers.set('Access-Control-Allow-Origin',origin);
  const reply = (status, body) => new Response(JSON.stringify(body), {status,headers});
  if (origin && !origins.has(origin)) return reply(403,{error:'access denied'});
  if (req.method === 'OPTIONS') return new Response(null,{status:204,headers});
  if (req.method !== 'POST') return reply(405,{error:'method not allowed'});
  const url = Deno.env.get('SUPABASE_URL');
  const key = Deno.env.get('SI6_PUBLISHABLE_KEY');
  const email = Deno.env.get('SI6_OWNER_EMAIL');
  if (!url || !key || !key.startsWith('sb_publishable_') || !email) return reply(503,{error:'login unavailable'});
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
    if(auth.status===429) return reply(429,{error:'try again later'});
    if(!auth.ok) return reply(auth.status>=500?503:401,{error:'login denied'});
    const session=await auth.json();
    if(typeof session.access_token!=='string'||!Number.isFinite(session.expires_in)||session.expires_in<=0) return reply(503,{error:'login unavailable'});
    const check=await fetch(url+'/rest/v1/rpc/si6_is_owner',{
      method:'POST',headers:{apikey:key,Authorization:'Bearer '+session.access_token,'Content-Type':'application/json'},
      body:'{}',signal:AbortSignal.timeout(10000),redirect:'error'
    });
    if(!check.ok || await check.json()!==true) return reply(403,{error:'login denied'});
    // Never return user metadata, email, refresh token or upstream errors.
    return reply(200,{access_token:session.access_token,expires_in:session.expires_in});
  } catch {return reply(400,{error:'login request failed'});}
});

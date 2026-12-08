// DEV-020E: read-only cloud transport probe; no owner or machine credentials.
import {pathToFileURL} from 'node:url';
export async function probe({origin,key,fetchImpl=fetch}){
  if(typeof origin!=='string'||!/^https:\/\/[a-z0-9]+\.supabase\.co$/.test(origin))throw Error('invalid project origin');
  // Use ONLY a publishable key or its HTTP secret placeholder. Reject obvious privileged keys.
  if(typeof key!=='string'||!key.trim()||key.length>4096||/^sb_secret_|^eyJ/i.test(key)||/\s/.test(key))throw Error('publishable key or placeholder required');
  async function status(path,options){
    try{
      const r=await fetchImpl(origin+path,{...options,redirect:'error',cache:'no-store',credentials:'omit',signal:AbortSignal.timeout(20000)});
      const code=r.status;
      await r.body?.cancel();
      return code;
    }catch{return 0;}
  }
  const missing=await status('/auth/v1/settings',{method:'GET'});
  const configured=await status('/auth/v1/settings',{method:'GET',headers:{apikey:key}});
  // Read-only owner RPC. No token, no data mutations.
  const denied=await status('/rest/v1/rpc/si6_adaptation_status',{method:'POST',headers:{apikey:key,'Content-Type':'application/json'},body:'{}'});
  return {no_key_status:missing,configured_status:configured,anonymous_owner_rpc_status:denied,pass:[401,403].includes(missing)&&configured===200&&[401,403].includes(denied)};
}
if(process.argv[1]&&import.meta.url===pathToFileURL(process.argv[1]).href){
  try{
    const result=await probe({origin:process.env.SI6_SUPABASE_URL,key:process.env.SI6_PROBE_KEY});
    console.log(JSON.stringify(result));
    if(!result.pass)process.exitCode=1;
  }catch{console.error('SI6 probe configuration invalid');process.exitCode=1;}
}

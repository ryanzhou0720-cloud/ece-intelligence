import {test} from 'node:test';import assert from 'node:assert/strict';import {createMachineSession} from '../scripts/si6-machine-client.mjs';
const config={supabaseUrl:'https://synthetic.supabase.co',publishableKey:'sb_publishable_synthetic',scope:'daily',getCredentials:async()=>({email:'synthetic@example.invalid',password:'synthetic-test-only-password'})};
test('strict origin/key and scope; only authorized HTTPS paths',async()=>{const calls=[];const fetchImpl=async(url,options)=>{calls.push({url,options});if(url.includes('/token?'))return new Response(JSON.stringify({access_token:'synthetic-token',expires_in:3600,refresh_token:'unused'}));return new Response(JSON.stringify({technical_detail:'standard'}));};const session=await createMachineSession({...config,fetchImpl});await assert.rejects(()=>session.rpc('si6_machine_weekly_begin'));assert.equal((await session.rpc('si6_machine_daily_policy',{p_date:'2026-12-07'})).technical_detail,'standard');assert.equal(calls[1].options.headers.Authorization,'Bearer synthetic-token');assert.equal(calls[1].options.redirect,'error');assert(!calls[1].options.body.includes('password'));await session.close();await assert.rejects(()=>session.rpc('si6_machine_daily_policy'));await assert.rejects(()=>createMachineSession({...config,publishableKey:'sb_secret_invalid',fetchImpl}));await assert.rejects(()=>createMachineSession({...config,supabaseUrl:'http://synthetic.supabase.co',fetchImpl}));});
test('failure does not expose credential or server response',async()=>{await assert.rejects(()=>createMachineSession({...config,fetchImpl:async()=>new Response('synthetic-test-only-password',{status:401})}),e=>e.message==='machine HTTPS rejected (401)');await assert.rejects(()=>createMachineSession({...config,fetchImpl:async()=>{throw Error('synthetic-test-only-password')}}),e=>e.message==='machine HTTPS transport failed');});

import {probe} from '../scripts/cloud-preflight.mjs';
test('cloud probe only contacts approved read-only endpoints and returns status',async()=>{
 const seen=[];const key='synthetic-placeholder';
 const result=await probe({origin:'https://synthetic.supabase.co',key,fetchImpl:async(url,opts)=>{
  seen.push({url,opts});
  return new Response('synthetic body not returned',{status:opts.headers?.apikey?(url.includes('/settings')?200:401):401});
 }});
 assert.deepEqual(result,{no_key_status:401,configured_status:200,anonymous_owner_rpc_status:401,pass:true});
 assert.equal(seen.length,3);assert.equal(seen[0].opts.headers,undefined);
 assert.equal(seen[1].opts.headers.apikey,key);assert(seen.every(c=>c.opts.redirect==='error'));
 assert.equal(seen[2].opts.body,'{}');assert(!JSON.stringify(result).includes(key));
});
test('cloud probe fails closed for leaked anonymous access, network errors and privileged keys',async()=>{
 const input={origin:'https://synthetic.supabase.co',key:'synthetic-placeholder'};
 assert.equal((await probe({...input,fetchImpl:async()=>new Response(null,{status:200})})).pass,false);
 assert.equal((await probe({...input,fetchImpl:async()=>{throw Error('synthetic transport failure')}})).pass,false);
 for(const key of ['sb_secret_synthetic','eyJsynthetic',''])await assert.rejects(()=>probe({...input,key}));
 await assert.rejects(()=>probe({...input,origin:'https://synthetic.supabase.co.example.com'}));
});

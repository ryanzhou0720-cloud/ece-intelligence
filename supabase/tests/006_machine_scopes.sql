-- DEV-020D machine-role test: disposable isolated database only. Rollback.
begin;
do $$ declare o uuid; w date; a uuid:=gen_random_uuid(); b uuid:=gen_random_uuid(); begin
 select owner_id into strict o from si6_private.owner_account;
 if exists(select 1 from si6_private.machine_accounts) or exists(select 1 from si6_private.weekly_runs) then raise exception 'requires isolated fixture database'; end if;
 insert into auth.users(id) values(a),(b);
 insert into si6_private.machine_accounts(scope,account_id) values('weekly',a),('daily',b);
 w:=date_trunc('week',clock_timestamp() at time zone 'America/Toronto')::date-14;
 update si6_private.feedback_journal_origin set started_at=(w-30)::timestamp at time zone 'America/Toronto';
 insert into si6_private.feedback_journal(owner_id,kind,target_id,occurred_at,operation,feedback) values(o,'issue',(w-1)::text,((w-1)+time '12:00') at time zone 'America/Toronto','upsert','{"value_score":4,"technical_depth_score":null,"comprehension_score":null,"evaluation":"synthetic"}');
 perform set_config('si6.test_owner',o::text,true);
 perform set_config('si6.test_weekly',a::text,true);
 perform set_config('si6.test_daily',b::text,true);
 perform set_config('si6.test_week',w::text,true);
end $$;
set local role anon;
do $$ begin
 begin perform public.si6_machine_daily_policy(current_date); raise exception 'anon machine allowed'; exception when insufficient_privilege then null; end;
 begin perform public.si6_set_adaptation_paused(false); raise exception 'anon pause allowed'; exception when insufficient_privilege then null; end;
end $$;
reset role;
set local role authenticated;
do $$ begin
 perform set_config('request.jwt.claim.sub',current_setting('si6.test_owner'),true);
 perform set_config('request.jwt.claims',jsonb_build_object('sub',current_setting('si6.test_owner'),'role','authenticated')::text,true);
 if public.si6_adaptation_status() is distinct from true then raise exception 'default pause'; end if;
 begin perform public.si6_machine_weekly_begin(current_setting('si6.test_week')::date); raise exception 'owner machine allowed'; exception when insufficient_privilege then null; end;
 if public.si6_set_adaptation_paused(false) is distinct from false then raise exception 'owner resume'; end if;
end $$;
reset role;
set local role authenticated;
do $$ declare r jsonb; p jsonb; w date:=current_setting('si6.test_week')::date; begin
 perform set_config('request.jwt.claim.sub',current_setting('si6.test_weekly'),true);
 perform set_config('request.jwt.claims',jsonb_build_object('sub',current_setting('si6.test_weekly'),'role','authenticated')::text,true);
 if public.si6_is_owner() or exists(select 1 from public.si6_issue_assessments) or exists(select 1 from public.si6_weekly_outputs) then raise exception 'weekly owner access'; end if;
 begin perform public.si6_machine_daily_policy(w); raise exception 'weekly daily scope allowed'; exception when insufficient_privilege then null; end;
 begin perform public.si6_set_adaptation_paused(true); raise exception 'machine pause allowed'; exception when insufficient_privilege then null; end;
 r:=public.si6_machine_weekly_begin(w);
 if r->>'status'<>'open' then raise exception 'begin status'; end if;
 p:=public.si6_machine_weekly_input((r->>'run_id')::uuid,array[w-1],'{}'::text[]);
 if jsonb_array_length(p->'snapshot')<>1 or jsonb_array_length(p->'changes')<>1 or p->'manifest'->'revision_ids'<>r->'revision_ids' then raise exception 'weekly payload'; end if;
 if p::text like '%owner_id%' or p::text like '%note%' then raise exception 'payload field leak'; end if;
 begin perform public.si6_machine_weekly_input((r->>'run_id')::uuid,array[w],'{}'::text[]); raise exception 'out of week scope' using errcode='P0002'; exception when raise_exception then null; end;
 perform set_config('si6.test_run',r->>'run_id',true);
end $$;
reset role;
set local role authenticated;
do $$ declare w date:=current_setting('si6.test_week')::date; p jsonb; begin
 perform set_config('request.jwt.claim.sub',current_setting('si6.test_daily'),true);
 perform set_config('request.jwt.claims',jsonb_build_object('sub',current_setting('si6.test_daily'),'role','authenticated')::text,true);
 p:=public.si6_machine_daily_policy(w);
 if p->>'technical_detail'<>'standard' or (select count(*) from jsonb_object_keys(p))<>6 then raise exception 'daily baseline'; end if;
 begin perform public.si6_machine_weekly_input(current_setting('si6.test_run')::uuid,'{}','{}'); raise exception 'daily feedback access'; exception when insufficient_privilege then null; end;
 begin perform public.si6_machine_weekly_publish(current_setting('si6.test_run')::uuid,'{}','{}'); raise exception 'daily publish allowed'; exception when insufficient_privilege then null; end;
 begin perform public.si6_machine_weekly_begin(w); raise exception 'daily begin allowed'; exception when insufficient_privilege then null; end;
 begin perform public.si6_adaptation_status(); raise exception 'daily owner status allowed'; exception when insufficient_privilege then null; end;
 if exists(select 1 from public.si6_annotations) then raise exception 'daily raw access'; end if;
end $$;
reset role;
set local role authenticated;
do $$ begin
 perform set_config('request.jwt.claim.sub',current_setting('si6.test_owner'),true);
 perform set_config('request.jwt.claims',jsonb_build_object('sub',current_setting('si6.test_owner'),'role','authenticated')::text,true);
 perform public.si6_set_adaptation_paused(true);
end $$;
reset role;
set local role authenticated;
do $$ begin
 perform set_config('request.jwt.claim.sub',current_setting('si6.test_weekly'),true);
 perform set_config('request.jwt.claims',jsonb_build_object('sub',current_setting('si6.test_weekly'),'role','authenticated')::text,true);
 begin perform public.si6_machine_weekly_input(current_setting('si6.test_run')::uuid,'{}','{}'); raise exception 'paused read allowed' using errcode='P0002'; exception when raise_exception then null; end;
 begin perform public.si6_machine_weekly_publish(current_setting('si6.test_run')::uuid,'{}','{}'); raise exception 'paused publish allowed' using errcode='P0002'; exception when raise_exception then null; end;
 perform public.si6_machine_weekly_abandon(current_setting('si6.test_run')::uuid);
end $$;
reset role;
-- Resume and publish via actual scoped RPC with a synthetic model result.
set local role authenticated;
do $$ begin
 perform set_config('request.jwt.claim.sub',current_setting('si6.test_owner'),true);
 perform set_config('request.jwt.claims',jsonb_build_object('sub',current_setting('si6.test_owner'),'role','authenticated')::text,true);
 perform public.si6_set_adaptation_paused(false);
end $$;
reset role;
do $$ declare w date:=current_setting('si6.test_week')::date; r uuid; begin
 -- The first historical run was abandoned. The next week re-pins its unconsumed input.
 r:=si6_private.begin_weekly_run(w+7);
 perform set_config('si6.test_second_run',r::text,true);
end $$;
set local role authenticated;
do $$ declare r uuid:=current_setting('si6.test_second_run')::uuid; w date:=current_setting('si6.test_week')::date; p jsonb; ids uuid[]; s uuid; result jsonb; begin
 perform set_config('request.jwt.claim.sub',current_setting('si6.test_weekly'),true);
 perform set_config('request.jwt.claims',jsonb_build_object('sub',current_setting('si6.test_weekly'),'role','authenticated')::text,true);
 p:=public.si6_machine_weekly_input(r,'{}'::date[],'{}'::text[]);
 select array_agg(value::uuid) into ids from jsonb_array_elements_text(p->'manifest'->'revision_ids');
 if cardinality(ids)<>1 or jsonb_array_length(p->'changes')<>1 then raise exception 'abandoned input not recovered'; end if;
 result:='{"analysis":"synthetic result","coverage_note":"synthetic limited coverage","strategy":{"priority_topics":["eda"],"technical_detail":"more","prerequisite_explanations":"standard","engineering_tradeoffs":"standard","quantitative_evidence":"standard","verification_focus":"standard"},"adjustments":[{"key":"adj-depth","label":"synthetic","detail":"synthetic"}],"verification_tasks":[]}'::jsonb;
 s:=public.si6_machine_weekly_publish(r,result,ids);
 if s<>public.si6_machine_weekly_publish(r,result,ids) or public.si6_machine_weekly_begin(w+7)->>'strategy_id'<>s::text then raise exception 'scoped publish retry'; end if;
 perform set_config('si6.test_strategy',s::text,true);
end $$;
reset role;
-- Historical publication is late by design; seed accepted activation for read-path check only.
update public.si6_weekly_outputs set status='active' where version_id=current_setting('si6.test_strategy')::uuid;
update si6_private.weekly_policies set activated_at=((current_setting('si6.test_week')::date+7+time '09:30') at time zone 'America/Toronto') where version_id=current_setting('si6.test_strategy')::uuid;
set local role authenticated;
do $$ declare p jsonb; begin
 perform set_config('request.jwt.claim.sub',current_setting('si6.test_daily'),true);
 perform set_config('request.jwt.claims',jsonb_build_object('sub',current_setting('si6.test_daily'),'role','authenticated')::text,true);
 p:=public.si6_machine_daily_policy(current_setting('si6.test_week')::date+8);
 if p->>'technical_detail'<>'more' or p->'priority_topics'<>'["eda"]'::jsonb or (select count(*) from jsonb_object_keys(p))<>6 then raise exception 'daily policy read'; end if;
 begin perform public.si6_owner_strategy_policy(current_setting('si6.test_strategy')::uuid); raise exception 'daily owner strategy access'; exception when insufficient_privilege then null; end;
end $$;
reset role;
set local role authenticated;
do $$ begin
 perform set_config('request.jwt.claim.sub',current_setting('si6.test_owner'),true);
 perform set_config('request.jwt.claims',jsonb_build_object('sub',current_setting('si6.test_owner'),'role','authenticated')::text,true);
 if public.si6_owner_strategy_policy(current_setting('si6.test_strategy')::uuid)->>'technical_detail'<>'more' then raise exception 'owner structured strategy view'; end if;
 perform public.si6_set_adaptation_paused(true);
end $$;
reset role;
set local role authenticated;
do $$ begin
 perform set_config('request.jwt.claim.sub',current_setting('si6.test_daily'),true);
 perform set_config('request.jwt.claims',jsonb_build_object('sub',current_setting('si6.test_daily'),'role','authenticated')::text,true);
 if public.si6_machine_daily_policy(current_setting('si6.test_week')::date+8)->>'technical_detail'<>'standard' then raise exception 'paused daily policy'; end if;
end $$;
reset role;
select 'DEV-020D machine scope checks passed; transaction rolled back' as result;
rollback;

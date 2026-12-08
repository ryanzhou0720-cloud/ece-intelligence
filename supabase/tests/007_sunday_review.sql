-- DEV-021C regression: DISPOSABLE database only, after migrations 001..007.
-- Historical dates exercise late rejection, proposal visibility and scope. Timely
-- finalization requires a separate controlled-clock integration acceptance.
begin;
do $$ declare o uuid; w date; a uuid:=gen_random_uuid(); b uuid:=gen_random_uuid(); begin
 select owner_id into strict o from si6_private.owner_account;
 if exists(select 1 from si6_private.machine_accounts) or exists(select 1 from si6_private.weekly_runs) or exists(select 1 from si6_private.feedback_journal) then raise exception 'requires clean disposable fixture'; end if;
 insert into auth.users(id) values(a),(b);
 insert into si6_private.machine_accounts(scope,account_id) values('weekly',a),('daily',b);
 w:=date_trunc('week',clock_timestamp() at time zone 'America/Toronto')::date-21;
 update si6_private.feedback_journal_origin set started_at=(w-30)::timestamp at time zone 'America/Toronto';
 perform set_config('si6.test_owner',o::text,true);
 perform set_config('si6.test_weekly',a::text,true);
 perform set_config('si6.test_daily',b::text,true);
 perform set_config('si6.test_week',w::text,true);
end $$;
set local role anon;
do $$ begin
 begin perform public.si6_machine_weekly_review_begin(current_date); raise exception 'anonymous review accepted'; exception when insufficient_privilege then null; end;
 begin perform public.si6_machine_weekly_finalize(gen_random_uuid(),null,'{}'); raise exception 'anonymous finalization accepted'; exception when insufficient_privilege then null; end;
end $$;
reset role;
set local role authenticated;
do $$ begin
 perform set_config('request.jwt.claim.sub',current_setting('si6.test_owner'),true);
 perform set_config('request.jwt.claims',jsonb_build_object('sub',current_setting('si6.test_owner'),'role','authenticated')::text,true);
 begin perform public.si6_machine_weekly_review_begin(current_setting('si6.test_week')::date); raise exception 'owner review RPC accepted'; exception when insufficient_privilege then null; end;
 perform public.si6_set_adaptation_paused(false);
end $$;
reset role;
set local role authenticated;
do $$ declare w date:=current_setting('si6.test_week')::date; r jsonb; rid uuid; result jsonb:='{"analysis":"synthetic","coverage_note":"","strategy":{"priority_topics":[],"technical_detail":"more","prerequisite_explanations":"standard","engineering_tradeoffs":"standard","quantitative_evidence":"standard","verification_focus":"standard"},"adjustments":[],"verification_tasks":[]}'::jsonb; begin
 perform set_config('request.jwt.claim.sub',current_setting('si6.test_weekly'),true);
 perform set_config('request.jwt.claims',jsonb_build_object('sub',current_setting('si6.test_weekly'),'role','authenticated')::text,true);
 r:=public.si6_machine_weekly_begin(w); rid:=(r->>'run_id')::uuid;
 if r->'revision_ids'<>'[]'::jsonb then raise exception 'expected empty week'; end if;
 begin perform public.si6_machine_weekly_publish(rid,result,'{}'); raise exception 'empty publication accepted' using errcode='P0002'; exception when raise_exception then null; end;
 perform public.si6_machine_weekly_skip(rid);
 if public.si6_machine_weekly_review_begin(w)->>'status'<>'skipped' then raise exception 'idle finalization not skipped'; end if;
end $$;
reset role;
do $$ declare o uuid:=current_setting('si6.test_owner')::uuid; w date:=current_setting('si6.test_week')::date+7; begin
 insert into si6_private.feedback_journal(owner_id,kind,target_id,occurred_at,operation,feedback) values
 (o,'issue',(w-1)::text,((w-1)+time '20:59') at time zone 'America/Toronto','upsert','{"value_score":4,"evaluation":"synthetic before cutoff"}'),
 (o,'issue',(w-2)::text,((w-1)+time '21:01') at time zone 'America/Toronto','upsert','{"value_score":3,"evaluation":"synthetic after cutoff"}');
end $$;
set local role authenticated;
do $$ declare w date:=current_setting('si6.test_week')::date+7; r jsonb; rid uuid; ids uuid[]; s uuid; result jsonb:='{"analysis":"synthetic analysis","coverage_note":"","strategy":{"priority_topics":["memory"],"technical_detail":"more","prerequisite_explanations":"standard","engineering_tradeoffs":"standard","quantitative_evidence":"standard","verification_focus":"standard"},"adjustments":[],"verification_tasks":[]}'::jsonb; begin
 perform set_config('request.jwt.claim.sub',current_setting('si6.test_weekly'),true);
 perform set_config('request.jwt.claims',jsonb_build_object('sub',current_setting('si6.test_weekly'),'role','authenticated')::text,true);
 r:=public.si6_machine_weekly_begin(w); rid:=(r->>'run_id')::uuid;
 if (r->>'cutoff')::timestamptz<>((w-1)+time '21:00') at time zone 'America/Toronto' then raise exception 'Sunday cutoff mismatch'; end if;
 select array_agg(value::uuid) into ids from jsonb_array_elements_text(r->'revision_ids');
 if cardinality(ids) is distinct from 1 then raise exception 'late daily input included'; end if;
 s:=public.si6_machine_weekly_publish(rid,result,ids);
 if s<>public.si6_machine_weekly_publish(rid,result,ids) then raise exception 'proposal retry mismatch'; end if;
 if public.si6_machine_weekly_review_begin(w)->>'status'<>'fallback' then raise exception 'late review did not fallback'; end if;
 begin perform public.si6_machine_weekly_finalize(rid,null,'{}'); raise exception 'late activation accepted' using errcode='P0002'; exception when raise_exception then null; end;
 perform set_config('si6.test_run',rid::text,true);
 perform set_config('si6.test_strategy',s::text,true);
end $$;
reset role;
do $$ begin
 if not exists(select 1 from public.si6_weekly_outputs where version_id=current_setting('si6.test_strategy')::uuid and status='proposed') then raise exception 'proposal status'; end if;
 if exists(select 1 from si6_private.weekly_policies where version_id=current_setting('si6.test_strategy')::uuid and activated_at is not null) then raise exception 'late strategy active'; end if;
 if (select count(*) from si6_private.weekly_consumed)<>1 then raise exception 'late revision consumed'; end if;
end $$;
set local role authenticated;
do $$ declare w date:=current_setting('si6.test_week')::date+7; begin
 perform set_config('request.jwt.claim.sub',current_setting('si6.test_daily'),true);
 perform set_config('request.jwt.claims',jsonb_build_object('sub',current_setting('si6.test_daily'),'role','authenticated')::text,true);
 if public.si6_machine_daily_policy(w)->>'technical_detail'<>'standard' then raise exception 'proposal leaked into daily policy'; end if;
 begin perform public.si6_machine_weekly_review_begin(w); raise exception 'daily review accepted'; exception when insufficient_privilege then null; end;
 begin perform public.si6_machine_weekly_finalize(current_setting('si6.test_run')::uuid,null,'{}'); raise exception 'daily finalization accepted'; exception when insufficient_privilege then null; end;
end $$;
reset role;
select 'DEV-021C historical scope/idle/late regression passed';
rollback;

-- DEV-021H: disposable-only integration test of all weekly access windows.
-- No production function changes: this transaction substitutes a test clock
-- in the relevant 007/008 function bodies, then rolls back all changes.
begin;
do $$ begin
 if current_database()<>'si6_dev018' or exists(select 1 from si6_private.machine_accounts) or exists(select 1 from si6_private.weekly_runs) or exists(select 1 from si6_private.feedback_journal) then raise exception 'requires clean disposable fixture'; end if;
end $$;
do $$ begin
 if not si6_private.weekly_phase_allows('2026-03-09','proposal','2026-03-09 01:00:00+00') or
 si6_private.weekly_phase_allows('2026-03-09','proposal','2026-03-09 00:59:59+00') or
 si6_private.weekly_phase_allows('2026-03-09','proposal','2026-03-09 04:00:00+00') or
 not si6_private.weekly_phase_allows('2026-11-02','proposal','2026-11-02 02:00:00+00') or
 si6_private.weekly_phase_allows('2026-11-02','proposal','2026-11-02 05:00:00+00') or
 not si6_private.weekly_phase_allows('2026-11-02','review','2026-11-02 14:00:00+00') or
 si6_private.weekly_phase_allows('2026-11-02','review','2026-11-02 15:00:00+00') or
 si6_private.weekly_phase_allows('2026-11-03','review','2026-11-03 14:00:00+00') or
 si6_private.weekly_phase_allows(null,'proposal',clock_timestamp()) or
 si6_private.weekly_phase_allows('2026-11-02','other',clock_timestamp()) then raise exception 'Toronto phase boundary'; end if;
end $$;
create function si6_private.test_review_clock() returns timestamptz
language sql stable set search_path='' as $$ select current_setting('si6.test_now')::timestamptz $$;
revoke all on function si6_private.test_review_clock() from public,anon,authenticated;
do $$ declare f regprocedure; src text; begin
 foreach f in array array['si6_private.begin_weekly_run(date)'::regprocedure,'si6_private.publish_weekly_run(uuid,jsonb,uuid[])'::regprocedure,'public.si6_machine_weekly_review_begin(date)'::regprocedure,'public.si6_machine_weekly_finalize(uuid,jsonb,uuid[])'::regprocedure,'si6_private.require_weekly_phase(date,text)'::regprocedure] loop
  src:=pg_get_functiondef(f);
  if strpos(src,'clock_timestamp()')=0 then raise exception 'test clock patch missing'; end if;
  execute replace(src,'clock_timestamp()','si6_private.test_review_clock()');
 end loop;
end $$;
do $$ declare o uuid; a uuid:=gen_random_uuid(); b uuid:=gen_random_uuid(); w date:=date_trunc('week',current_timestamp at time zone 'America/Toronto')::date-21; begin
 select owner_id into strict o from si6_private.owner_account;
 insert into auth.users(id) values(a),(b);
 insert into si6_private.machine_accounts(scope,account_id) values('weekly',a),('daily',b);
 update si6_private.feedback_journal_origin set started_at=(w-30)::timestamp at time zone 'America/Toronto';
 perform set_config('si6.test_owner',o::text,true);
 perform set_config('si6.test_weekly',a::text,true);
 perform set_config('si6.test_daily',b::text,true);
 perform set_config('si6.test_week',w::text,true);
 perform set_config('si6.test_now',(((w-1)+time '21:05') at time zone 'America/Toronto')::text,true);
 insert into si6_private.feedback_journal(owner_id,kind,target_id,occurred_at,operation,feedback) values(o,'issue',(w-1)::text,((w-1)+time '20:00') at time zone 'America/Toronto','upsert','{"value_score":4,"evaluation":"synthetic"}');
end $$;
set local role authenticated;
do $$ begin
 perform set_config('request.jwt.claim.sub',current_setting('si6.test_owner'),true);
 perform public.si6_set_adaptation_paused(false);
end $$;
reset role;
-- First week: timely Sunday proposal, no review response, no second model result.
set local role authenticated;
do $$ declare w date:=current_setting('si6.test_week')::date; r jsonb; rid uuid; ids uuid[]; s uuid; result jsonb:='{"analysis":"synthetic","coverage_note":"","strategy":{"priority_topics":["memory"],"technical_detail":"more","prerequisite_explanations":"standard","engineering_tradeoffs":"standard","quantitative_evidence":"standard","verification_focus":"standard"},"adjustments":[],"verification_tasks":[]}'::jsonb; begin
 perform set_config('request.jwt.claim.sub',current_setting('si6.test_weekly'),true);
 perform set_config('si6.test_now',(((w-1)+time '20:59:59') at time zone 'America/Toronto')::text,true);
 begin perform public.si6_machine_weekly_begin(w); raise exception 'early begin accepted' using errcode='P0002'; exception when insufficient_privilege then if sqlerrm<>'weekly access window closed' then raise; end if; end;
 perform set_config('si6.test_now',(((w-1)+time '21:05') at time zone 'America/Toronto')::text,true);
 begin perform public.si6_machine_weekly_begin(w-7); raise exception 'historical week accepted' using errcode='P0002'; exception when insufficient_privilege then if sqlerrm<>'weekly access window closed' then raise; end if; end;
 r:=public.si6_machine_weekly_begin(w); rid:=(r->>'run_id')::uuid;
 if public.si6_machine_weekly_input(rid,array[w-1],'{}'::text[])->'manifest'->>'run_id'<>rid::text then raise exception 'in-window read failed'; end if;
 perform set_config('si6.test_now',(w::timestamp at time zone 'America/Toronto')::text,true);
 begin perform public.si6_machine_weekly_begin(w); raise exception 'midnight begin accepted' using errcode='P0002'; exception when insufficient_privilege then if sqlerrm<>'weekly access window closed' then raise; end if; end;
 begin perform public.si6_machine_weekly_input(rid,array[w-1],'{}'::text[]); raise exception 'midnight input accepted' using errcode='P0002'; exception when insufficient_privilege then if sqlerrm<>'weekly access window closed' then raise; end if; end;
 begin perform public.si6_machine_weekly_publish(rid,result,'{}'); raise exception 'midnight publish accepted' using errcode='P0002'; exception when insufficient_privilege then if sqlerrm<>'weekly access window closed' then raise; end if; end;
 begin perform public.si6_machine_weekly_skip(rid); raise exception 'midnight skip accepted' using errcode='P0002'; exception when insufficient_privilege then if sqlerrm<>'weekly access window closed' then raise; end if; end;
 begin perform public.si6_machine_weekly_abandon(rid); raise exception 'midnight abandon accepted' using errcode='P0002'; exception when insufficient_privilege then if sqlerrm<>'weekly access window closed' then raise; end if; end;
 perform set_config('si6.test_now',(((w-1)+time '23:59:59') at time zone 'America/Toronto')::text,true);
 select array_agg(value::uuid) into ids from jsonb_array_elements_text(r->'revision_ids');
 s:=public.si6_machine_weekly_publish(rid,result,ids);
 begin perform public.si6_machine_weekly_review_begin(w); raise exception 'early review accepted' using errcode='P0002'; exception when insufficient_privilege then if sqlerrm<>'weekly access window closed' then raise; end if; end;
 begin perform public.si6_machine_weekly_finalize(rid,null,'{}'); raise exception 'early finalize accepted' using errcode='P0002'; exception when insufficient_privilege then if sqlerrm<>'weekly access window closed' then raise; end if; end;
 perform set_config('si6.test_first_run',rid::text,true);
 perform set_config('si6.test_first_strategy',s::text,true);
end $$;
reset role;
do $$ begin
 if not exists(select 1 from public.si6_weekly_outputs where version_id=current_setting('si6.test_first_strategy')::uuid and status='proposed') then raise exception 'Sunday not proposed'; end if;
 if exists(select 1 from si6_private.weekly_policies where activated_at is not null) then raise exception 'Sunday prematurely activated'; end if;
end $$;
set local role authenticated;
do $$ declare w date:=current_setting('si6.test_week')::date; r jsonb; rid uuid:=current_setting('si6.test_first_run')::uuid; s uuid:=current_setting('si6.test_first_strategy')::uuid; begin
 perform set_config('request.jwt.claim.sub',current_setting('si6.test_weekly'),true);
 perform set_config('si6.test_now',((w+time '10:00') at time zone 'America/Toronto')::text,true);
 begin perform public.si6_machine_weekly_review_begin(w); raise exception '10am review accepted' using errcode='P0002'; exception when insufficient_privilege then if sqlerrm<>'weekly access window closed' then raise; end if; end;
 begin perform public.si6_machine_weekly_finalize(rid,null,'{}'); raise exception '10am finalize accepted' using errcode='P0002'; exception when insufficient_privilege then if sqlerrm<>'weekly access window closed' then raise; end if; end;
 perform set_config('si6.test_now',((w+time '09:00') at time zone 'America/Toronto')::text,true);
 r:=public.si6_machine_weekly_review_begin(w);
 if r->>'status'<>'ready' or r->'revision_ids'<>'[]'::jsonb then raise exception 'empty review manifest'; end if;
 begin perform public.si6_machine_weekly_finalize(rid,r->'original','{}'); raise exception 'empty review accepted replacement' using errcode='P0002'; exception when raise_exception then null; end;
 if public.si6_machine_weekly_finalize(rid,null,'{}')<>s then raise exception 'reuse changed version'; end if;
 if public.si6_machine_weekly_finalize(rid,null,'{}')<>s or public.si6_machine_weekly_review_begin(w)->>'status'<>'finalized' then raise exception 'finalization retry'; end if;
end $$;
reset role;
set local role authenticated;
do $$ declare w date:=current_setting('si6.test_week')::date; p jsonb; begin
 perform set_config('request.jwt.claim.sub',current_setting('si6.test_daily'),true);
 p:=public.si6_machine_daily_policy(w);
 if p->>'technical_detail'<>'more' or p->'priority_topics'<>'["memory"]'::jsonb then raise exception 'first effective policy missing'; end if;
end $$;
reset role;
-- Second week: a current proposal correction, plus unrelated late daily feedback.
do $$ declare w date:=current_setting('si6.test_week')::date+7; o uuid:=current_setting('si6.test_owner')::uuid; begin
 perform set_config('si6.test_now',(((w-1)+time '21:05') at time zone 'America/Toronto')::text,true);
 insert into si6_private.feedback_journal(owner_id,kind,target_id,occurred_at,operation,feedback) values(o,'issue',(w-1)::text,((w-1)+time '20:00') at time zone 'America/Toronto','upsert','{"value_score":2,"evaluation":"synthetic second"}');
end $$;
set local role authenticated;
do $$ declare w date:=current_setting('si6.test_week')::date+7; r jsonb; rid uuid; ids uuid[]; s uuid; result jsonb:='{"analysis":"synthetic second","coverage_note":"","strategy":{"priority_topics":["eda"],"technical_detail":"more","prerequisite_explanations":"standard","engineering_tradeoffs":"standard","quantitative_evidence":"standard","verification_focus":"standard"},"adjustments":[{"key":"adj-depth","label":"depth","detail":"synthetic"}],"verification_tasks":[]}'::jsonb; begin
 perform set_config('request.jwt.claim.sub',current_setting('si6.test_weekly'),true);
 r:=public.si6_machine_weekly_begin(w); rid:=(r->>'run_id')::uuid;
 select array_agg(value::uuid) into ids from jsonb_array_elements_text(r->'revision_ids');
 s:=public.si6_machine_weekly_publish(rid,result,ids);
 perform set_config('si6.test_second_run',rid::text,true);
 perform set_config('si6.test_second_strategy',s::text,true);
end $$;
reset role;
set local role authenticated;
do $$ begin
 perform set_config('request.jwt.claim.sub',current_setting('si6.test_owner'),true);
 insert into public.si6_weekly_feedback(version_id,target_key,disposition,evaluation) values(current_setting('si6.test_second_strategy')::uuid,'adj-depth','revise','synthetic correction');
end $$;
reset role;
-- Only the disposable fixture's journal event timestamps are repositioned.
do $$ declare w date:=current_setting('si6.test_week')::date+7; o uuid:=current_setting('si6.test_owner')::uuid; begin
 update si6_private.feedback_journal set occurred_at=((w-1)+time '22:00') at time zone 'America/Toronto' where owner_id=o and kind='strategy' and target_id=current_setting('si6.test_second_strategy')||'/adj-depth';
 insert into si6_private.feedback_journal(owner_id,kind,target_id,occurred_at,operation,feedback) values(o,'issue',(w-2)::text,((w-1)+time '22:01') at time zone 'America/Toronto','upsert','{"evaluation":"synthetic late daily"}');
end $$;
set local role authenticated;
do $$ declare w date:=current_setting('si6.test_week')::date+7; r jsonb; rid uuid:=current_setting('si6.test_second_run')::uuid; ids uuid[]; s uuid; revised jsonb; begin
 perform set_config('request.jwt.claim.sub',current_setting('si6.test_weekly'),true);
 perform set_config('si6.test_now',((w+time '09:05') at time zone 'America/Toronto')::text,true);
 r:=public.si6_machine_weekly_review_begin(w);
 if r->>'status'<>'ready' or jsonb_array_length(r->'changes')<>1 or r->'changes'->0->>'kind'<>'strategy' then raise exception 'review scope'; end if;
 select array_agg(value::uuid) into ids from jsonb_array_elements_text(r->'revision_ids');
 if cardinality(ids)<>1 or public.si6_machine_weekly_review_begin(w)->'revision_ids'<>r->'revision_ids' then raise exception 'review pin mismatch'; end if;
 begin perform public.si6_machine_weekly_finalize(rid,null,ids); raise exception 'correction ignored' using errcode='P0002'; exception when raise_exception then null; end;
 revised:=jsonb_set(r->'original','{strategy}','{"priority_topics":[],"technical_detail":"standard","prerequisite_explanations":"standard","engineering_tradeoffs":"standard","quantitative_evidence":"standard","verification_focus":"standard"}'::jsonb);
 begin perform public.si6_machine_weekly_finalize(rid,revised,'{}'); raise exception 'inexact ack accepted' using errcode='P0002'; exception when raise_exception then null; end;
 begin perform public.si6_machine_weekly_finalize(rid,jsonb_set(revised,'{strategy,min_score}','1'),ids); raise exception 'invalid replacement accepted' using errcode='P0002'; exception when raise_exception then null; end;
 s:=public.si6_machine_weekly_finalize(rid,revised,ids);
 if s=current_setting('si6.test_second_strategy')::uuid then raise exception 'revised version not independent'; end if;
 if public.si6_machine_weekly_finalize(rid,revised,ids)<>s then raise exception 'revised retry'; end if;
 perform set_config('si6.test_final_strategy',s::text,true);
end $$;
reset role;
do $$ begin
 if not exists(select 1 from public.si6_weekly_outputs where version_id=current_setting('si6.test_second_strategy')::uuid and status='superseded') then raise exception 'old proposal status'; end if;
 if not exists(select 1 from public.si6_weekly_feedback where version_id=current_setting('si6.test_second_strategy')::uuid and target_key='adj-depth') then raise exception 'feedback target changed'; end if;
 if not exists(select 1 from public.si6_weekly_outputs where version_id=current_setting('si6.test_final_strategy')::uuid and status='active') then raise exception 'replacement inactive'; end if;
 if (select count(*) from si6_private.weekly_consumed)<>3 then raise exception 'incorrect revision consumption'; end if;
 if (select count(*) from si6_private.weekly_policies)<>3 then raise exception 'unexpected policy versions'; end if;
end $$;
set local role authenticated;
do $$ declare w date:=current_setting('si6.test_week')::date+7; p jsonb; begin
 perform set_config('request.jwt.claim.sub',current_setting('si6.test_daily'),true);
 p:=public.si6_machine_daily_policy(w);
 if p->>'technical_detail'<>'standard' or p->'priority_topics'<>'[]'::jsonb then raise exception 'replacement not applied'; end if;
 p:=public.si6_machine_daily_policy(w-7);
 if p->>'technical_detail'<>'more' or p->'priority_topics'<>'["memory"]'::jsonb then raise exception 'historical snapshot lost'; end if;
end $$;
reset role;
set local role authenticated;
do $$ declare w date:=current_setting('si6.test_week')::date+7; begin
 perform set_config('request.jwt.claim.sub',current_setting('si6.test_daily'),true);
 perform set_config('si6.test_now',((w+time '09:30') at time zone 'America/Toronto')::text,true);
 begin perform public.si6_machine_weekly_review_begin(w); raise exception 'daily review accepted' using errcode='P0002'; exception when insufficient_privilege then if sqlerrm<>'machine scope denied' then raise; end if; end;
 perform set_config('si6.test_now',((w+time '10:00') at time zone 'America/Toronto')::text,true);
 if public.si6_machine_daily_policy(w)->>'technical_detail'<>'standard' then raise exception 'daily read not available at 10'; end if;
end $$;
reset role;
-- Simulate an interrupted analysis and a failed publish, then retry and roll forward.
set local role authenticated;
do $$ declare w date:=current_setting('si6.test_week')::date+14; r jsonb; again jsonb; rid uuid; ids uuid[]; begin
 perform set_config('request.jwt.claim.sub',current_setting('si6.test_weekly'),true);
 perform set_config('si6.test_now',(((w-1)+time '21:10') at time zone 'America/Toronto')::text,true);
 r:=public.si6_machine_weekly_begin(w); rid:=(r->>'run_id')::uuid;
 if r->>'status'<>'open' or jsonb_array_length(r->'revision_ids')<>1 then raise exception 'late feedback not preserved'; end if;
 select array_agg(value::uuid) into ids from jsonb_array_elements_text(r->'revision_ids');
 begin perform public.si6_machine_weekly_publish(rid,'{}'::jsonb,ids); raise exception 'invalid output accepted' using errcode='P0002'; exception when raise_exception then if sqlerrm<>'invalid weekly result' then raise; end if; end;
 again:=public.si6_machine_weekly_begin(w);
 if again->>'run_id'<>rid::text or again->'revision_ids'<>r->'revision_ids' or again->>'status'<>'open' then raise exception 'interrupted run retry mismatch'; end if;
 perform set_config('si6.test_interrupted_run',rid::text,true);
 perform set_config('si6.test_interrupted_revisions',(r->'revision_ids')::text,true);
 perform set_config('si6.test_now',(((w+6)+time '21:10') at time zone 'America/Toronto')::text,true);
 again:=public.si6_machine_weekly_begin(w+7);
 if again->>'run_id'=rid::text or again->'revision_ids'<>r->'revision_ids' or again->>'status'<>'open' then raise exception 'rollforward lost unconsumed feedback'; end if;
 begin perform public.si6_machine_weekly_input(rid,'{}'::date[],'{}'::text[]); raise exception 'old run input accepted' using errcode='P0002'; exception when insufficient_privilege then if sqlerrm<>'weekly access window closed' then raise; end if; end;
end $$;
reset role;
do $$ begin
 if not exists(select 1 from si6_private.weekly_runs where run_id=current_setting('si6.test_interrupted_run')::uuid and status='abandoned') then raise exception 'old run not abandoned'; end if;
 if (select count(*) from si6_private.weekly_consumed)<>3 or (select count(*) from si6_private.weekly_policies)<>3 then raise exception 'failed execution consumed or published data'; end if;
end $$;
select 'DEV021J_INTERRUPTION_RETRY_ROLLFORWARD_PASS';
select 'DEV021H_WINDOW_SCOPE_AND_FINALIZATION_PASS';
rollback;

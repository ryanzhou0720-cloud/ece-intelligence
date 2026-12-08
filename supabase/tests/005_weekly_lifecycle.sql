-- DEV-020C: isolated lifecycle tests, always rollback. No real model result.
begin;
do $$
declare o uuid; w date; r uuid; r2 uuid; s uuid; base jsonb; result jsonb; ids uuid[]; n int; late_id uuid;
begin
 select owner_id into strict o from si6_private.owner_account;
 w:=date_trunc('week',clock_timestamp() at time zone 'America/Toronto')::date-28;
 -- Test only on disposable database: move origin for synthetic historical cutoff fixtures.
 if exists(select 1 from si6_private.weekly_runs) then raise exception 'requires empty isolated run ledger'; end if;
 update si6_private.feedback_journal_origin set started_at=(w-30)::timestamp at time zone 'America/Toronto';
 base:=si6_private.neutral_policy();
 if not si6_private.validate_weekly_policy(base) or si6_private.validate_weekly_policy(base||'{"min_score":1}'::jsonb) or si6_private.validate_weekly_policy(base||'{"priority_topics":["eda","eda"]}'::jsonb) or si6_private.validate_weekly_policy(base||'{"technical_detail":null}'::jsonb) then raise exception 'policy validation'; end if;
 if si6_private.daily_weekly_policy(w)<>base then raise exception 'baseline'; end if;
 result:=jsonb_build_object('analysis','synthetic analysis','coverage_note','synthetic coverage','strategy',base||'{"priority_topics":["eda"],"technical_detail":"more"}'::jsonb,'adjustments',jsonb_build_array(jsonb_build_object('key','adj-depth','label','synthetic adjustment','detail','synthetic detail')),'verification_tasks','[]'::jsonb);
 if not si6_private.validate_weekly_result(result) or si6_private.validate_weekly_result(result||'{"extra":true}'::jsonb) or si6_private.validate_weekly_result(result||'{"analysis":null}'::jsonb) or si6_private.validate_weekly_result(result||'{"verification_tasks":[null]}'::jsonb) then raise exception 'result validation'; end if;
 insert into si6_private.feedback_journal(owner_id,kind,target_id,occurred_at,operation,feedback) values
 (o,'issue',(w-2)::text,((w-2)+time '12:00') at time zone 'America/Toronto','upsert','{"value_score":3,"technical_depth_score":null,"comprehension_score":null,"evaluation":"synthetic old"}'),
 (o,'issue',(w-2)::text,((w-1)+time '12:00') at time zone 'America/Toronto','upsert','{"value_score":4,"technical_depth_score":null,"comprehension_score":null,"evaluation":"synthetic edited"}');
 r:=si6_private.begin_weekly_run(w);
 if r<>si6_private.begin_weekly_run(w) then raise exception 'begin retry'; end if;
 select array_agg(revision_id order by revision_id) into ids from si6_private.weekly_run_inputs where run_id=r;
 if cardinality(ids)<>2 or si6_private.weekly_run_manifest(r)->'revision_ids'<>to_jsonb(ids) then raise exception 'pinned count/manifest'; end if;
 if (select count(*) from si6_private.weekly_run_changes(r))<>1 or not exists(select 1 from si6_private.weekly_run_snapshot(r) where feedback->>'value_score'='4') then raise exception 'snapshot collapse'; end if;
 insert into si6_private.feedback_journal(owner_id,kind,target_id,occurred_at,operation,feedback) values(o,'issue',(w-2)::text,((w-1)+time '13:00') at time zone 'America/Toronto','delete',null) returning revision_id into late_id;
 if not exists(select 1 from si6_private.weekly_run_snapshot(r) where feedback->>'value_score'='4') then raise exception 'snapshot changed'; end if;
 begin perform si6_private.publish_weekly_run(r,result,'{}'::uuid[]); raise exception 'ack accepted' using errcode='P0002'; exception when raise_exception then null; end;
 begin perform si6_private.publish_weekly_run(r,result||'{"strategy":{"min_score":1}}'::jsonb,ids); raise exception 'invalid result accepted' using errcode='P0002'; exception when raise_exception then null; end;
 if exists(select 1 from si6_private.weekly_consumed where revision_id=any(ids)) then raise exception 'failed publication consumed revisions'; end if;
 s:=si6_private.publish_weekly_run(r,result,ids);
 if s<>si6_private.publish_weekly_run(r,result,ids) then raise exception 'publish retry'; end if;
 if (select count(*) from si6_private.weekly_consumed where run_id=r)<>2 or exists(select 1 from si6_private.weekly_consumed where revision_id=late_id) then raise exception 'consume scope'; end if;
 if (select count(*) from public.si6_weekly_targets where version_id=s)<>2 then raise exception 'strategy targets'; end if;
 if not exists(select 1 from public.si6_weekly_outputs where version_id=s and status='proposed') then raise exception 'late activation'; end if;
 if si6_private.daily_weekly_policy(w+1)<>base then raise exception 'late strategy applied'; end if;
 -- Seed an already accepted active policy for read-path tests; do not pretend wall-clock publication is tested.
 update public.si6_weekly_outputs set status='active' where version_id=s;
 update si6_private.weekly_policies set activated_at=((w+time '09:30') at time zone 'America/Toronto') where version_id=s;
 if si6_private.daily_weekly_policy(w-1)<>base or si6_private.daily_weekly_policy(w+7)<>result->'strategy' then raise exception 'effective fallback'; end if;
 r2:=si6_private.begin_weekly_run(w+7);
 if (select count(*) from si6_private.weekly_run_inputs where run_id=r2)<>1 or not exists(select 1 from si6_private.weekly_run_changes(r2) where revision_id=late_id and operation='delete') then raise exception 'late change lost'; end if;
 begin perform si6_private.skip_weekly_run(r2); raise exception 'pending run skipped' using errcode='P0002'; exception when raise_exception then null; end;
 perform si6_private.abandon_weekly_run(r2);
 if exists(select 1 from si6_private.weekly_consumed where revision_id=late_id) then raise exception 'abandoned consumed'; end if;
 r2:=si6_private.begin_weekly_run(w+14);
 if not exists(select 1 from si6_private.weekly_run_inputs where run_id=r2 and revision_id=late_id) then raise exception 'abandoned revision lost'; end if;
 s:=si6_private.publish_weekly_run(r2,result,array[late_id]);
 if si6_private.daily_weekly_policy(w+15)<>result->'strategy' then raise exception 'fallback lost'; end if;
 r2:=si6_private.begin_weekly_run(w+21);
 if exists(select 1 from si6_private.weekly_run_inputs where run_id=r2) then raise exception 'duplicate consumption'; end if;
 if si6_private.pending_weekly_proposal(w+21)->'policy' is distinct from result->'strategy' then raise exception 'late proposal lost'; end if;
 begin perform si6_private.skip_weekly_run(r2); raise exception 'unapplied proposal skipped' using errcode='P0002'; exception when raise_exception then null; end;
 -- Simulate an accepted previous policy to verify that empty weeks can skip.
 update public.si6_weekly_outputs set status='active' where version_id=s;
 update si6_private.weekly_policies set activated_at=((w+14+time '09:30') at time zone 'America/Toronto') where version_id=s;
 perform si6_private.skip_weekly_run(r2); perform si6_private.skip_weekly_run(r2);
 if not exists(select 1 from si6_private.weekly_runs where run_id=r2 and status='skipped') then raise exception 'empty run skip'; end if;
 perform set_config('si6.test_run',r::text,true);
end $$;
set local role authenticated;
do $$ begin
 begin perform si6_private.begin_weekly_run(current_date); raise exception 'browser begin allowed'; exception when insufficient_privilege then null; end;
 begin perform si6_private.daily_weekly_policy(current_date); raise exception 'browser machine read allowed'; exception when insufficient_privilege then null; end;
 begin perform 1 from si6_private.weekly_consumed; raise exception 'browser ledger access'; exception when insufficient_privilege then null; end;
 begin perform si6_private.publish_weekly_run(current_setting('si6.test_run')::uuid,'{}','{}'); raise exception 'browser publish allowed'; exception when insufficient_privilege then null; end;
end $$;
reset role;
set local role anon;
do $$ begin
 begin perform si6_private.weekly_run_snapshot(current_setting('si6.test_run')::uuid); raise exception 'guest snapshot access'; exception when insufficient_privilege then null; end;
 begin perform si6_private.daily_weekly_policy(current_date); raise exception 'guest strategy access'; exception when insufficient_privilege then null; end;
end $$;
reset role;
select 'DEV-020C lifecycle checks passed; transaction rolled back' as result;
rollback;

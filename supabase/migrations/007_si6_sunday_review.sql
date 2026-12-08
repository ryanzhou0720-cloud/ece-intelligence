-- DEV-021C candidate: Sunday cutoff and optional Monday finalization.
-- Apply only after 006 on a disposable test stack first. Existing hosted adaptation must stay paused.
-- Existing historical migration files and output versions are preserved.
begin;
do $$ begin
 if (select paused from si6_private.adaptation_control where singleton) is distinct from true then raise exception 'pause adaptation before migration'; end if;
 if exists(select 1 from si6_private.weekly_runs where status='open') then raise exception 'finish or abandon open legacy runs before migration'; end if;
end $$;

alter table si6_private.weekly_runs
 add column review_status text check(review_status in ('pending','finalized','expired')),
 add column review_pinned_at timestamptz,
 add column final_strategy_id uuid,
 add column final_analysis_id uuid,
 add foreign key(owner_id,final_strategy_id) references public.si6_weekly_outputs(owner_id,version_id),
 add foreign key(owner_id,final_analysis_id) references public.si6_weekly_outputs(owner_id,version_id),
 add constraint weekly_review_state check(
  (review_status is null and review_pinned_at is null and final_strategy_id is null and final_analysis_id is null)
  or (review_status is not null and status='published' and
    ((review_status='finalized' and review_pinned_at is not null and final_strategy_id is not null and final_analysis_id is not null)
     or (review_status in ('pending','expired') and final_strategy_id is null and final_analysis_id is null))));
-- One run may have a proposal and a distinct immutable revised version. Existing
-- public partial unique index still enforces one active strategy per effective week.
alter table si6_private.weekly_policies drop constraint weekly_policies_owner_id_run_id_key;
create index weekly_policies_run_idx on si6_private.weekly_policies(owner_id,run_id);

create or replace function si6_private.begin_weekly_run(p_week date) returns uuid
language plpgsql security definer set search_path='' as $$
declare o uuid; r uuid; c timestamptz; w bigint; n int;
begin
 perform pg_catalog.pg_advisory_xact_lock(61020,4);
 select owner_id into strict o from si6_private.owner_account where singleton;
 if p_week is null or extract(isodow from p_week)<>1 then raise exception 'Monday required'; end if;
 select run_id into r from si6_private.weekly_runs where owner_id=o and effective_week=p_week;
 if found then return r; end if;
 c:=((p_week-1)+time '21:00') at time zone 'America/Toronto';
 if c>clock_timestamp() or c<(select started_at from si6_private.feedback_journal_origin where singleton) then raise exception 'cutoff outside captured history'; end if;
 if exists(select 1 from si6_private.weekly_runs where owner_id=o and (status='open' or effective_week>p_week)) then raise exception 'open or later run exists'; end if;
 select coalesce(max(sequence),0) into w from si6_private.feedback_journal where owner_id=o;
 select count(*) into n from si6_private.feedback_journal j where j.owner_id=o and j.sequence<=w and j.occurred_at<=c and not exists(select 1 from si6_private.weekly_consumed x where x.revision_id=j.revision_id);
 if n>200 then raise exception 'pending revision overflow; no inputs consumed'; end if;
 insert into si6_private.weekly_runs(owner_id,effective_week,cutoff,watermark) values(o,p_week,c,w) returning run_id into r;
 insert into si6_private.weekly_run_inputs(owner_id,run_id,revision_id)
 select o,r,j.revision_id from si6_private.feedback_journal j where j.owner_id=o and j.sequence<=w and j.occurred_at<=c and not exists(select 1 from si6_private.weekly_consumed x where x.revision_id=j.revision_id);
 return r;
end $$;

create or replace function si6_private.publish_weekly_run(p_run uuid,p_result jsonb,p_ack uuid[]) returns uuid
language plpgsql security definer set search_path='' as $$
declare r si6_private.weekly_runs%rowtype; a uuid; s uuid; item jsonb; pos int:=0; expected uuid[]; now_at timestamptz; state text; summary_text text;
begin
 perform pg_catalog.pg_advisory_xact_lock(61020,4);
 select x.* into strict r from si6_private.weekly_runs x join si6_private.owner_account o using(owner_id) where x.run_id=p_run;
 if r.status='published' then return r.strategy_id; end if;
 if r.status<>'open' then raise exception 'run not open'; end if;
 select coalesce(array_agg(revision_id order by revision_id),'{}'::uuid[]) into expected from si6_private.weekly_run_inputs where owner_id=r.owner_id and run_id=p_run;
 if p_ack is null or (select coalesce(array_agg(v order by v),'{}'::uuid[]) from unnest(p_ack) v) is distinct from expected then raise exception 'pinned input acknowledgement mismatch'; end if;
 -- Server-side idle gate: do not allow a model or client to invent a proposal for a healthy empty week.
 if cardinality(expected)=0 and si6_private.pending_weekly_proposal(r.effective_week) is null
 and not exists(select 1 from si6_private.weekly_policies where owner_id=r.owner_id and jsonb_array_length(verification_tasks)>0) then raise exception 'empty healthy week must skip'; end if;
 if not si6_private.validate_weekly_result(p_result) then raise exception 'invalid weekly result'; end if;
 now_at:=clock_timestamp();
 -- A Sunday result is never active until the separate Monday finalization.
 state:='proposed';
 insert into public.si6_weekly_outputs(owner_id,kind,week_start,status,summary,coverage_note) values(r.owner_id,'analysis',r.effective_week-7,'ready',p_result->>'analysis',p_result->>'coverage_note') returning version_id into a;
 -- Keep free-text detail on individual targets; summary is bounded and contains no raw feedback.
 summary_text:='每周调整策略：'||jsonb_array_length(p_result->'adjustments')||' 项调整。';
 insert into public.si6_weekly_outputs(owner_id,kind,week_start,status,summary) values(r.owner_id,'strategy',r.effective_week,state,summary_text) returning version_id into s;
 insert into public.si6_weekly_targets(owner_id,version_id,kind,target_key,label) values(r.owner_id,a,'analysis','overall','每周分析'),(r.owner_id,s,'strategy','overall','整体策略');
 for item in select value from jsonb_array_elements(p_result->'adjustments') loop
  pos:=pos+1;
  insert into public.si6_weekly_targets(owner_id,version_id,kind,target_key,label,detail,position) values(r.owner_id,s,'strategy',item->>'key',item->>'label',item->>'detail',pos);
 end loop;
 insert into si6_private.weekly_policies(owner_id,version_id,run_id,policy,activated_at,verification_tasks) values(r.owner_id,s,p_run,p_result->'strategy',case when state='active' then now_at end,p_result->'verification_tasks');
 insert into si6_private.weekly_consumed(revision_id,owner_id,run_id) select revision_id,owner_id,run_id from si6_private.weekly_run_inputs where owner_id=r.owner_id and run_id=p_run;
 update si6_private.weekly_runs set status='published',finished_at=now_at,analysis_id=a,strategy_id=s,
 review_status=case when now_at<((r.effective_week+time '09:00') at time zone 'America/Toronto') then 'pending' else 'expired' end where owner_id=r.owner_id and run_id=p_run;
 return s;
end $$;

-- Reconstruct the original immutable result for current-proposal review only.
create function si6_private.weekly_original_result(p_run uuid) returns jsonb
language sql stable security definer set search_path='' as $$
 select jsonb_build_object('analysis',a.summary,'coverage_note',coalesce(a.coverage_note,''),
 'strategy',p.policy,'verification_tasks',p.verification_tasks,'adjustments',
 coalesce((select jsonb_agg(jsonb_build_object('key',t.target_key,'label',t.label,'detail',t.detail) order by t.position)
 from public.si6_weekly_targets t where t.owner_id=r.owner_id and t.version_id=r.strategy_id and t.target_key<>'overall'),'[]'::jsonb))
 from si6_private.weekly_runs r join si6_private.owner_account o using(owner_id)
 join public.si6_weekly_outputs a on a.owner_id=r.owner_id and a.version_id=r.analysis_id
 join si6_private.weekly_policies p on p.owner_id=r.owner_id and p.version_id=r.strategy_id
 where r.run_id=p_run and r.status='published'
$$;

-- Weekly scope only. Pin exact current proposal feedback once under the existing
-- journal lock. Late daily or historical-version inputs remain for next Sunday.
create function public.si6_machine_weekly_review_begin(p_week date) returns jsonb
language plpgsql security definer set search_path='' as $$
declare r si6_private.weekly_runs%rowtype; t timestamptz; c timestamptz; deadline timestamptz; ids uuid[]; changes jsonb; original jsonb; payload jsonb;
begin
 perform si6_private.require_machine('weekly');
 perform pg_catalog.pg_advisory_xact_lock(61020,4);
 if (select paused from si6_private.adaptation_control where singleton) is distinct from false then raise exception 'adaptation paused'; end if;
 if p_week is null or extract(isodow from p_week)<>1 then raise exception 'Monday required'; end if;
 t:=clock_timestamp(); c:=(p_week+time '09:00') at time zone 'America/Toronto'; deadline:=(p_week+time '10:00') at time zone 'America/Toronto';
 select x.* into r from si6_private.weekly_runs x join si6_private.owner_account o using(owner_id) where x.effective_week=p_week;
 if found and r.review_status='finalized' then return jsonb_build_object('status','finalized','version_id',r.final_strategy_id); end if;
 if t<c then return jsonb_build_object('status','wait'); end if;
 if r.status='skipped' then return jsonb_build_object('status','skipped'); end if;
 if t>=deadline then
  update si6_private.weekly_runs set review_status='expired' where owner_id=r.owner_id and run_id=r.run_id and review_status='pending';
  return jsonb_build_object('status','fallback');
 end if;
 if r.review_status is distinct from 'pending' or r.status is distinct from 'published' or r.finished_at>=c then return jsonb_build_object('status','fallback'); end if;
 if r.review_pinned_at is null then
  insert into si6_private.weekly_run_inputs(owner_id,run_id,revision_id)
  select r.owner_id,r.run_id,j.revision_id from si6_private.feedback_journal j
  join public.si6_weekly_targets target on target.owner_id=j.owner_id and target.kind=j.kind and target.version_id::text||'/'||target.target_key=j.target_id
  where j.owner_id=r.owner_id and (target.version_id=r.analysis_id or target.version_id=r.strategy_id)
   and j.occurred_at>=r.finished_at and j.occurred_at<c
   and not exists(select 1 from si6_private.weekly_consumed z where z.revision_id=j.revision_id);
  update si6_private.weekly_runs set review_pinned_at=t where owner_id=r.owner_id and run_id=r.run_id;
 end if;
 select coalesce(array_agg(i.revision_id order by i.revision_id),'{}'::uuid[]) into ids
 from si6_private.weekly_run_inputs i where i.owner_id=r.owner_id and i.run_id=r.run_id
 and not exists(select 1 from si6_private.weekly_consumed z where z.revision_id=i.revision_id);
 if cardinality(ids)>200 then raise exception 'review revision overflow; no input consumed'; end if;
 select coalesce(jsonb_agg(to_jsonb(j) - 'owner_id' order by j.sequence),'[]'::jsonb) into changes
 from si6_private.feedback_journal j where j.owner_id=r.owner_id and j.revision_id=any(ids);
 original:=si6_private.weekly_original_result(r.run_id);
 if not coalesce(si6_private.validate_weekly_result(original),false) then raise exception 'invalid stored proposal'; end if;
 payload:=jsonb_build_object('status','ready','run_id',r.run_id,'effective_week',p_week,'original',original,
 'proposal',jsonb_build_object('analysis_id',r.analysis_id,'strategy_id',r.strategy_id,'published_at',r.finished_at,
 'adjustment_keys',coalesce((select jsonb_agg(t.target_key order by t.position) from public.si6_weekly_targets t where t.owner_id=r.owner_id and t.version_id=r.strategy_id and t.target_key<>'overall'),'[]'::jsonb)),
 'revision_ids',to_jsonb(ids),'changes',changes);
 if octet_length(payload::text)>750000 then raise exception 'review payload overflow; no input consumed'; end if;
 return payload;
end $$;

-- A null result is permitted ONLY when the pinned latest effective feedback is empty.
-- A revision produces new immutable outputs; all old target IDs remain valid.
-- Activation and exact review acknowledgement are atomic; no late activation.
create function public.si6_machine_weekly_finalize(p_run uuid,p_result jsonb,p_ack uuid[]) returns uuid
language plpgsql security definer set search_path='' as $$
declare r si6_private.weekly_runs%rowtype; ids uuid[]; has_feedback boolean; a uuid; s uuid; item jsonb; pos int:=0; t timestamptz; deadline timestamptz;
begin
 perform si6_private.require_machine('weekly');
 perform pg_catalog.pg_advisory_xact_lock(61020,4);
 if (select paused from si6_private.adaptation_control where singleton) is distinct from false then raise exception 'adaptation paused'; end if;
 select x.* into strict r from si6_private.weekly_runs x join si6_private.owner_account o using(owner_id) where x.run_id=p_run;
 if r.review_status='finalized' then return r.final_strategy_id; end if;
 t:=clock_timestamp(); deadline:=(r.effective_week+time '10:00') at time zone 'America/Toronto';
 if r.review_status is distinct from 'pending' or r.review_pinned_at is null or t<((r.effective_week+time '09:00') at time zone 'America/Toronto') or t>=deadline then raise exception 'review not finalizable'; end if;
 select coalesce(array_agg(i.revision_id order by i.revision_id),'{}'::uuid[]) into ids from si6_private.weekly_run_inputs i
 where i.owner_id=r.owner_id and i.run_id=r.run_id and not exists(select 1 from si6_private.weekly_consumed z where z.revision_id=i.revision_id);
 if p_ack is null or (select coalesce(array_agg(v order by v),'{}'::uuid[]) from unnest(p_ack) v) is distinct from ids then raise exception 'review acknowledgement mismatch'; end if;
 select exists(select 1 from (select distinct on(j.kind,j.target_id) j.operation from si6_private.feedback_journal j where j.owner_id=r.owner_id and j.revision_id=any(ids) order by j.kind,j.target_id,j.sequence desc) latest where latest.operation='upsert') into has_feedback;
 if has_feedback then
  if not coalesce(si6_private.validate_weekly_result(p_result),false) then raise exception 'valid revised result required'; end if;
  insert into public.si6_weekly_outputs(owner_id,kind,week_start,status,summary,coverage_note) values(r.owner_id,'analysis',r.effective_week-7,'ready',p_result->>'analysis',p_result->>'coverage_note') returning version_id into a;
  insert into public.si6_weekly_outputs(owner_id,kind,week_start,status,summary) values(r.owner_id,'strategy',r.effective_week,'proposed','每周调整策略：'||jsonb_array_length(p_result->'adjustments')||' 项调整。') returning version_id into s;
  insert into public.si6_weekly_targets(owner_id,version_id,kind,target_key,label) values(r.owner_id,a,'analysis','overall','每周分析'),(r.owner_id,s,'strategy','overall','整体策略');
  for item in select value from jsonb_array_elements(p_result->'adjustments') loop
   pos:=pos+1;
   insert into public.si6_weekly_targets(owner_id,version_id,kind,target_key,label,detail,position) values(r.owner_id,s,'strategy',item->>'key',item->>'label',item->>'detail',pos);
  end loop;
  insert into si6_private.weekly_policies(owner_id,version_id,run_id,policy,activated_at,verification_tasks) values(r.owner_id,s,p_run,p_result->'strategy',null,p_result->'verification_tasks');
  update public.si6_weekly_outputs set status='superseded' where owner_id=r.owner_id and version_id=r.strategy_id and status='proposed';
 else
  if p_result is not null then raise exception 'empty review must reuse proposal'; end if;
  a:=r.analysis_id; s:=r.strategy_id;
 end if;
 -- Recheck the real time after all output construction; late transaction rolls back.
 t:=clock_timestamp();
 if t>=deadline then raise exception 'finalization deadline elapsed'; end if;
 update public.si6_weekly_outputs set status='active' where owner_id=r.owner_id and version_id=s and kind='strategy' and status='proposed';
 if not found then raise exception 'proposal not activatable'; end if;
 update si6_private.weekly_policies set activated_at=t where owner_id=r.owner_id and version_id=s;
 if not found then raise exception 'policy missing'; end if;
 insert into si6_private.weekly_consumed(revision_id,owner_id,run_id) select v,r.owner_id,p_run from unnest(ids) v;
 update si6_private.weekly_runs set review_status='finalized',final_strategy_id=s,final_analysis_id=a where owner_id=r.owner_id and run_id=p_run;
 return s;
end $$;
revoke all on function si6_private.weekly_original_result(uuid) from public,anon,authenticated;
revoke all on function public.si6_machine_weekly_review_begin(date),public.si6_machine_weekly_finalize(uuid,jsonb,uuid[]) from public,anon,authenticated;
grant execute on function public.si6_machine_weekly_review_begin(date),public.si6_machine_weekly_finalize(uuid,jsonb,uuid[]) to authenticated;
commit;

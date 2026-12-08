-- DEV-021H: server-authoritative Toronto access windows for weekly machine RPCs.
-- Forward-only candidate, after 007. No changes to tables, owner UI, daily policy,
-- historic feedback or credentials. Deploy only after isolated acceptance.
begin;
do $$ begin
 if (select paused from si6_private.adaptation_control where singleton) is distinct from true then raise exception 'pause adaptation before migration'; end if;
 if exists(select 1 from si6_private.weekly_runs where status='open') then raise exception 'open weekly run'; end if;
end $$;
-- A pure predicate with an explicit timestamp is PRIVATE; the live guards always
-- use clock_timestamp(), never caller-supplied timestamps or JWT metadata.
create function si6_private.weekly_phase_allows(p_week date,p_phase text,p_now timestamptz) returns boolean
language sql stable set search_path='' as $$
 select coalesce(extract(isodow from p_week)=1 and case p_phase
  when 'proposal' then p_now>=((p_week-1)+time '21:00') at time zone 'America/Toronto'
                       and p_now<p_week::timestamp at time zone 'America/Toronto'
  when 'review' then p_now>=(p_week+time '09:00') at time zone 'America/Toronto'
                     and p_now<(p_week+time '10:00') at time zone 'America/Toronto'
  else false end,false)
$$;
create function si6_private.require_weekly_phase(p_week date,p_phase text) returns void
language plpgsql set search_path='' as $$
begin
 if not si6_private.weekly_phase_allows(p_week,p_phase,clock_timestamp()) then
  raise exception 'weekly access window closed' using errcode='42501';
 end if;
end $$;
create function si6_private.require_weekly_run_phase(p_run uuid,p_phase text) returns void
language plpgsql set search_path='' as $$
declare w date;
begin
 select r.effective_week into w from si6_private.weekly_runs r join si6_private.owner_account o using(owner_id) where r.run_id=p_run;
 perform si6_private.require_weekly_phase(w,p_phase);
end $$;
revoke all on function si6_private.weekly_phase_allows(date,text,timestamptz),si6_private.require_weekly_phase(date,text),si6_private.require_weekly_run_phase(uuid,text) from public,anon,authenticated;
create or replace function public.si6_machine_weekly_begin(p_week date) returns jsonb
language plpgsql security definer set search_path='' as $$
declare r uuid; st text; sid uuid;
begin
 perform si6_private.require_machine('weekly');
 perform pg_catalog.pg_advisory_xact_lock(61020,4);
 if (select paused from si6_private.adaptation_control where singleton) then raise exception 'adaptation paused'; end if;
 perform si6_private.require_weekly_phase(p_week,'proposal');
 -- Roll an unfinished earlier week forward without consuming its feedback.
 -- Any invalid future-week request rolls back this update with the failed begin.
 update si6_private.weekly_runs x set status='abandoned',finished_at=clock_timestamp()
 from si6_private.owner_account o where x.owner_id=o.owner_id and x.status='open' and x.effective_week<p_week;
 r:=si6_private.begin_weekly_run(p_week);
 select status,strategy_id into strict st,sid from si6_private.weekly_runs where run_id=r;
 perform si6_private.require_weekly_phase(p_week,'proposal');
 if st='open' then return si6_private.weekly_run_manifest(r)||jsonb_build_object('status',st); end if;
 return jsonb_build_object('run_id',r,'status',st,'strategy_id',sid);
end $$;

create or replace function public.si6_machine_weekly_input(p_run uuid,p_issue_dates date[],p_article_ids text[]) returns jsonb
language plpgsql security definer set search_path='' as $$
declare r si6_private.weekly_runs%rowtype; snap jsonb; changes jsonb; pending jsonb; tasks jsonb; payload jsonb; missing_context boolean;
begin
 perform si6_private.require_machine('weekly');
 perform pg_catalog.pg_advisory_xact_lock(61020,4);
 if (select paused from si6_private.adaptation_control where singleton) then raise exception 'adaptation paused'; end if;
 perform si6_private.require_weekly_run_phase(p_run,'proposal');
 select x.* into strict r from si6_private.weekly_runs x join si6_private.owner_account o using(owner_id) where x.run_id=p_run and x.status='open';
 if p_issue_dates is null or p_article_ids is null or cardinality(p_issue_dates)>7 or cardinality(p_article_ids)>70
 or exists(select 1 from unnest(p_issue_dates) d where d is null or d<r.effective_week-7 or d>=r.effective_week)
 or exists(select 1 from unnest(p_article_ids) a where a is null or a !~ '^[a-z][a-z0-9._:-]{2,127}$') then raise exception 'invalid target scope'; end if;
 select coalesce(jsonb_agg(to_jsonb(j) order by j.sequence),'[]'::jsonb) into snap from si6_private.weekly_run_snapshot(p_run) j
 where (j.kind='issue' and j.target_id=any(array(select d::text from unnest(p_issue_dates) d))) or (j.kind='article' and j.target_id=any(p_article_ids));
 -- Context is sourced from the immutable version and target, not from the owner's text.
 select coalesce(jsonb_agg(to_jsonb(j)||case when j.kind in ('analysis','strategy') then jsonb_build_object('context',case when length(ctx.text)>6000 then left(ctx.text,5960)||' [context excerpt; see version in SI6]' else ctx.text end) else '{}'::jsonb end order by j.sequence),'[]'::jsonb),
 coalesce(bool_or(j.kind in ('analysis','strategy') and t.target_key is null),false)
 into changes,missing_context from si6_private.weekly_run_changes(p_run) j
 left join public.si6_weekly_targets t on t.owner_id=r.owner_id and t.version_id::text||'/'||t.target_key=j.target_id and t.kind=j.kind
 left join public.si6_weekly_outputs s on s.owner_id=t.owner_id and s.version_id=t.version_id
 left join si6_private.weekly_policies wp on wp.owner_id=t.owner_id and wp.version_id=t.version_id
 cross join lateral (select case when t.target_key='overall' then coalesce(s.summary,'')||case when wp.policy is null then '' else E'\n'||wp.policy::text end else coalesce(t.label,'')||': '||coalesce(t.detail,'')||case when wp.policy is null then '' else E'\n'||wp.policy::text end end as text) ctx;
 if missing_context then raise exception 'weekly context missing'; end if;
 pending:=si6_private.pending_weekly_proposal(r.effective_week);
 -- Unresolved verification tasks are conservatively carried, not marked done.
 select coalesce(jsonb_agg(t order by t),'[]'::jsonb) into tasks from (
 select distinct v.value#>>'{}' as t from si6_private.weekly_policies w cross join lateral jsonb_array_elements(w.verification_tasks) v
 where w.owner_id=r.owner_id
 ) q;
 if jsonb_array_length(tasks)>30 then raise exception 'outstanding verification overflow'; end if;
 payload:=jsonb_build_object('manifest',si6_private.weekly_run_manifest(p_run),'snapshot',snap,'changes',changes,'previousStrategy',si6_private.daily_weekly_policy(r.effective_week-1),'pendingProposal',pending,'outstanding',tasks);
 if octet_length(payload::text)>750000 then raise exception 'payload overflow; no revisions consumed'; end if;
 perform si6_private.require_weekly_run_phase(p_run,'proposal');
 return payload;
end $$;

create or replace function public.si6_machine_weekly_publish(p_run uuid,p_result jsonb,p_ack uuid[]) returns uuid
language plpgsql security definer set search_path='' as $$
declare sid uuid;
begin
 perform si6_private.require_machine('weekly');
 perform pg_catalog.pg_advisory_xact_lock(61020,4);
 if (select paused from si6_private.adaptation_control where singleton) then raise exception 'adaptation paused'; end if;
 perform si6_private.require_weekly_run_phase(p_run,'proposal');
 sid:=si6_private.publish_weekly_run(p_run,p_result,p_ack);
 perform si6_private.require_weekly_run_phase(p_run,'proposal');
 return sid;
end $$;

create or replace function public.si6_machine_weekly_skip(p_run uuid) returns void
language plpgsql security definer set search_path='' as $$
begin
 perform si6_private.require_machine('weekly');
 perform pg_catalog.pg_advisory_xact_lock(61020,4);
 if (select paused from si6_private.adaptation_control where singleton) then raise exception 'adaptation paused'; end if;
 perform si6_private.require_weekly_run_phase(p_run,'proposal');
 perform si6_private.skip_weekly_run(p_run);
 perform si6_private.require_weekly_run_phase(p_run,'proposal');
end $$;

create or replace function public.si6_machine_weekly_abandon(p_run uuid) returns void
language plpgsql security definer set search_path='' as $$
begin
 perform si6_private.require_machine('weekly');
 perform pg_catalog.pg_advisory_xact_lock(61020,4);
 if (select paused from si6_private.adaptation_control where singleton) then raise exception 'adaptation paused'; end if;
 perform si6_private.require_weekly_run_phase(p_run,'proposal');
 perform si6_private.abandon_weekly_run(p_run);
 perform si6_private.require_weekly_run_phase(p_run,'proposal');
end $$;

create or replace function public.si6_machine_weekly_review_begin(p_week date) returns jsonb
language plpgsql security definer set search_path='' as $$
declare r si6_private.weekly_runs%rowtype; t timestamptz; c timestamptz; deadline timestamptz; ids uuid[]; changes jsonb; original jsonb; payload jsonb;
begin
 perform si6_private.require_machine('weekly');
 perform pg_catalog.pg_advisory_xact_lock(61020,4);
 if (select paused from si6_private.adaptation_control where singleton) is distinct from false then raise exception 'adaptation paused'; end if;
 if p_week is null or extract(isodow from p_week)<>1 then raise exception 'Monday required'; end if;
 perform si6_private.require_weekly_phase(p_week,'review');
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
 perform si6_private.require_weekly_phase(p_week,'review');
 return payload;
end $$;

create or replace function public.si6_machine_weekly_finalize(p_run uuid,p_result jsonb,p_ack uuid[]) returns uuid
language plpgsql security definer set search_path='' as $$
declare r si6_private.weekly_runs%rowtype; ids uuid[]; has_feedback boolean; a uuid; s uuid; item jsonb; pos int:=0; t timestamptz; deadline timestamptz;
begin
 perform si6_private.require_machine('weekly');
 perform pg_catalog.pg_advisory_xact_lock(61020,4);
 if (select paused from si6_private.adaptation_control where singleton) is distinct from false then raise exception 'adaptation paused'; end if;
 perform si6_private.require_weekly_run_phase(p_run,'review');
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
 perform si6_private.require_weekly_run_phase(p_run,'review');
 return s;
end $$;
commit;

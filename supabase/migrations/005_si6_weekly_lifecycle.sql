-- DEV-020C: admin-only run pinning, atomic publication/consumption and policy fallback.
-- Apply once after 004. No machine credentials, public RPC or schedule.
begin;
create table si6_private.weekly_runs (
 owner_id uuid not null references auth.users(id),
 run_id uuid not null default gen_random_uuid(),
 effective_week date not null check(extract(isodow from effective_week)=1),
 cutoff timestamptz not null,
 watermark bigint not null check(watermark>=0),
 status text not null default 'open' check(status in ('open','published','skipped','abandoned')),
 created_at timestamptz not null default clock_timestamp(),
 finished_at timestamptz,
 analysis_id uuid,
 strategy_id uuid,
 primary key(owner_id,run_id),
 unique(owner_id,effective_week),
 foreign key(owner_id,analysis_id) references public.si6_weekly_outputs(owner_id,version_id),
 foreign key(owner_id,strategy_id) references public.si6_weekly_outputs(owner_id,version_id),
 check((status='open')=(finished_at is null)),
 check((status='published' and analysis_id is not null and strategy_id is not null) or
       (status<>'published' and analysis_id is null and strategy_id is null))
);
create unique index weekly_single_open on si6_private.weekly_runs(owner_id) where status='open';
create table si6_private.weekly_run_inputs (
 owner_id uuid not null,
 run_id uuid not null,
 revision_id uuid not null references si6_private.feedback_journal(revision_id),
 primary key(owner_id,run_id,revision_id),
 foreign key(owner_id,run_id) references si6_private.weekly_runs(owner_id,run_id)
);
create table si6_private.weekly_consumed (
 revision_id uuid primary key,
 owner_id uuid not null,
 run_id uuid not null,
 consumed_at timestamptz not null default clock_timestamp(),
 foreign key(owner_id,run_id,revision_id) references si6_private.weekly_run_inputs(owner_id,run_id,revision_id)
);
create table si6_private.weekly_policies (
 owner_id uuid not null,
 version_id uuid not null,
 run_id uuid not null,
 policy jsonb not null,
 activated_at timestamptz,
 verification_tasks jsonb not null,
 primary key(owner_id,version_id),
 unique(owner_id,run_id),
 foreign key(owner_id,version_id) references public.si6_weekly_outputs(owner_id,version_id),
 foreign key(owner_id,run_id) references si6_private.weekly_runs(owner_id,run_id)
);
do $$ declare t text; begin
 foreach t in array array['weekly_runs','weekly_run_inputs','weekly_consumed','weekly_policies'] loop
  execute format('alter table si6_private.%I enable row level security',t);
  execute format('revoke all on si6_private.%I from public,anon,authenticated',t);
 end loop;
end $$;

create function si6_private.neutral_policy() returns jsonb
language sql immutable set search_path='' as $$
 select '{"priority_topics":[],"technical_detail":"standard","prerequisite_explanations":"standard","engineering_tradeoffs":"standard","quantitative_evidence":"standard","verification_focus":"standard"}'::jsonb
$$;
create function si6_private.validate_weekly_policy(p jsonb) returns boolean
language plpgsql immutable set search_path='' as $$
declare k text; t jsonb;
begin
 if jsonb_typeof(p) is distinct from 'object' then return false; end if;
 if (select count(*) from jsonb_object_keys(p))<>6 or not (p ?& array['priority_topics','technical_detail','prerequisite_explanations','engineering_tradeoffs','quantitative_evidence','verification_focus']) then return false; end if;
 if jsonb_typeof(p->'priority_topics') is distinct from 'array' then return false; end if;
 if jsonb_array_length(p->'priority_topics')>4 then return false; end if;
 for t in select value from jsonb_array_elements(p->'priority_topics') loop
   if jsonb_typeof(t) is distinct from 'string' or not (t#>>'{}'=any(array['digital_design','computer_architecture','memory','interconnect','eda','physical_design','process','packaging','ai_hardware','hardware_security','industry'])) then return false; end if;
 end loop;
 if (select count(distinct value) from jsonb_array_elements(p->'priority_topics'))<>jsonb_array_length(p->'priority_topics') then return false; end if;
 foreach k in array array['technical_detail','prerequisite_explanations','engineering_tradeoffs','quantitative_evidence','verification_focus'] loop
   if jsonb_typeof(p->k) is distinct from 'string' or not (p->>k=any(array['standard','more'])) then return false; end if;
 end loop;
 return true;
end $$;
create function si6_private.valid_weekly_text(x jsonb, max_chars int, allow_empty boolean) returns boolean
language sql immutable set search_path='' as $$
 select coalesce(jsonb_typeof(x)='string' and char_length(x#>>'{}')<=max_chars and (allow_empty or (x#>>'{}') ~ '[^[:space:]]'),false)
$$;
create function si6_private.validate_weekly_result(p jsonb) returns boolean
language plpgsql immutable set search_path='' as $$
declare a jsonb; t jsonb; keys text[]:='{}';
begin
 if jsonb_typeof(p) is distinct from 'object' then return false; end if;
 if (select count(*) from jsonb_object_keys(p))<>5 or not (p ?& array['analysis','coverage_note','strategy','adjustments','verification_tasks']) then return false; end if;
 if not si6_private.valid_weekly_text(p->'analysis',20000,false) or not si6_private.valid_weekly_text(p->'coverage_note',4000,true) or not si6_private.validate_weekly_policy(p->'strategy') then return false; end if;
 if jsonb_typeof(p->'adjustments') is distinct from 'array' or jsonb_typeof(p->'verification_tasks') is distinct from 'array' then return false; end if;
 if jsonb_array_length(p->'adjustments')>10 or jsonb_array_length(p->'verification_tasks')>30 then return false; end if;
 for a in select value from jsonb_array_elements(p->'adjustments') loop
   if jsonb_typeof(a) is distinct from 'object' then return false; end if;
   if (select count(*) from jsonb_object_keys(a))<>3 or not (a ?& array['key','label','detail']) then return false; end if;
   if jsonb_typeof(a->'key') is distinct from 'string' or a->>'key' !~ '^adj-[a-z0-9-]{1,80}$' or a->>'key'=any(keys) or not si6_private.valid_weekly_text(a->'label',200,false) or not si6_private.valid_weekly_text(a->'detail',4000,false) then return false; end if;
   keys:=array_append(keys,a->>'key');
 end loop;
 for t in select value from jsonb_array_elements(p->'verification_tasks') loop
   if not si6_private.valid_weekly_text(t,2000,false) then return false; end if;
 end loop;
 return true;
end $$;

alter table si6_private.weekly_policies add constraint weekly_policy_valid check(si6_private.validate_weekly_policy(policy));
-- Pin eligible revision identities and the journal watermark under the same lock as 004.
-- Repeated begin returns the same run; no subsequent writes can change its pinned inputs.
create function si6_private.begin_weekly_run(p_week date) returns uuid
language plpgsql security definer set search_path='' as $$
declare o uuid; r uuid; c timestamptz; w bigint; n int;
begin
 perform pg_catalog.pg_advisory_xact_lock(61020,4);
 select owner_id into strict o from si6_private.owner_account where singleton;
 if p_week is null or extract(isodow from p_week)<>1 then raise exception 'Monday required'; end if;
 select run_id into r from si6_private.weekly_runs where owner_id=o and effective_week=p_week;
 if found then return r; end if;
 c:=(p_week+time '09:00') at time zone 'America/Toronto';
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
-- Exact acknowledgment set, separated from the model-facing collapsed change rows.
create function si6_private.weekly_run_manifest(p_run uuid) returns jsonb
language plpgsql security definer set search_path='' as $$
declare r si6_private.weekly_runs%rowtype; ids uuid[];
begin
 select x.* into strict r from si6_private.weekly_runs x join si6_private.owner_account o using(owner_id) where x.run_id=p_run and x.status='open';
 select coalesce(array_agg(revision_id order by revision_id),'{}'::uuid[]) into ids from si6_private.weekly_run_inputs where owner_id=r.owner_id and run_id=r.run_id;
 return jsonb_build_object('run_id',r.run_id,'effective_week',r.effective_week,'cutoff',r.cutoff,'revision_ids',to_jsonb(ids));
end $$;
-- Pinned current state (all captured targets, not yet public archive filtered).
create function si6_private.weekly_run_snapshot(p_run uuid)
returns table(sequence bigint,revision_id uuid,kind text,target_id text,occurred_at timestamptz,feedback jsonb)
language plpgsql security definer set search_path='' as $$
declare r si6_private.weekly_runs%rowtype;
begin
 select x.* into strict r from si6_private.weekly_runs x join si6_private.owner_account o using(owner_id) where x.run_id=p_run and x.status='open';
 return query select l.sequence,l.revision_id,l.kind,l.target_id,l.occurred_at,l.feedback from (
  select distinct on(j.kind,j.target_id) j.sequence,j.revision_id,j.kind,j.target_id,j.occurred_at,j.operation,j.feedback
  from si6_private.feedback_journal j where j.owner_id=r.owner_id and j.sequence<=r.watermark and j.occurred_at<=r.cutoff
  order by j.kind,j.target_id,j.sequence desc
 ) l where l.operation='upsert' order by l.sequence;
end $$;
-- Only latest pending change per target is returned; older revisions remain pinned for consumption.
-- Weekly output context / public registry enrichment remains a trusted adapter responsibility.
create function si6_private.weekly_run_changes(p_run uuid)
returns table(sequence bigint,revision_id uuid,kind text,target_id text,occurred_at timestamptz,operation text,feedback jsonb)
language plpgsql security definer set search_path='' as $$
declare r si6_private.weekly_runs%rowtype;
begin
 select x.* into strict r from si6_private.weekly_runs x join si6_private.owner_account o using(owner_id) where x.run_id=p_run and x.status='open';
 return query select l.sequence,l.revision_id,l.kind,l.target_id,l.occurred_at,l.operation,l.feedback from (
  select distinct on(j.kind,j.target_id) j.sequence,j.revision_id,j.kind,j.target_id,j.occurred_at,j.operation,j.feedback
  from si6_private.weekly_run_inputs i join si6_private.feedback_journal j using(revision_id)
  where i.owner_id=r.owner_id and i.run_id=r.run_id order by j.kind,j.target_id,j.sequence desc
 ) l order by l.sequence;
end $$;

-- Publish atomically. All pinned IDs must be acknowledged by the trusted adapter.
-- Return the existing strategy version on retry of a successfully published run.
create function si6_private.publish_weekly_run(p_run uuid,p_result jsonb,p_ack uuid[]) returns uuid
language plpgsql security definer set search_path='' as $$
declare r si6_private.weekly_runs%rowtype; a uuid; s uuid; item jsonb; pos int:=0; expected uuid[]; now_at timestamptz; state text; summary_text text;
begin
 perform pg_catalog.pg_advisory_xact_lock(61020,4);
 select x.* into strict r from si6_private.weekly_runs x join si6_private.owner_account o using(owner_id) where x.run_id=p_run;
 if r.status='published' then return r.strategy_id; end if;
 if r.status<>'open' then raise exception 'run not open'; end if;
 select coalesce(array_agg(revision_id order by revision_id),'{}'::uuid[]) into expected from si6_private.weekly_run_inputs where owner_id=r.owner_id and run_id=p_run;
 if p_ack is null or (select coalesce(array_agg(v order by v),'{}'::uuid[]) from unnest(p_ack) v) is distinct from expected then raise exception 'pinned input acknowledgement mismatch'; end if;
 if not si6_private.validate_weekly_result(p_result) then raise exception 'invalid weekly result'; end if;
 now_at:=clock_timestamp();
 -- A late strategy is visible for evaluation, but never backdated or silently activated midweek.
 state:=case when now_at<((r.effective_week+time '10:00') at time zone 'America/Toronto') then 'active' else 'proposed' end;
 if state='active' and exists(select 1 from public.si6_weekly_outputs where owner_id=r.owner_id and week_start=r.effective_week and kind='strategy' and status='active') then raise exception 'active strategy already exists'; end if;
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
 update si6_private.weekly_runs set status='published',finished_at=now_at,analysis_id=a,strategy_id=s where owner_id=r.owner_id and run_id=p_run;
 return s;
end $$;
-- Return a late proposal not yet superseded by a later active policy.
-- Only the future weekly adapter may use this; the daily path never receives proposals.
create function si6_private.pending_weekly_proposal(p_week date) returns jsonb
language sql stable security definer set search_path='' as $$
 select jsonb_build_object('effective_week',s.week_start,'policy',w.policy)
 from si6_private.weekly_policies w join public.si6_weekly_outputs s using(owner_id,version_id) join si6_private.owner_account o using(owner_id)
 where s.kind='strategy' and s.status='proposed' and s.week_start<p_week
 and not exists(select 1 from public.si6_weekly_outputs a where a.owner_id=s.owner_id and a.kind='strategy' and a.status='active' and a.week_start>=s.week_start and a.week_start<p_week)
 order by s.week_start desc,s.created_at desc limit 1
$$;
-- No new revisions and no previous recorded verification work: skip without generating outputs.
-- Until task-resolution ledger exists, nonempty previous verification tasks block this shortcut.
create function si6_private.skip_weekly_run(p_run uuid) returns void
language plpgsql security definer set search_path='' as $$
declare r si6_private.weekly_runs%rowtype;
begin
 perform pg_catalog.pg_advisory_xact_lock(61020,4);
 select x.* into strict r from si6_private.weekly_runs x join si6_private.owner_account o using(owner_id) where x.run_id=p_run;
 if r.status='skipped' then return; end if;
 if r.status<>'open' or exists(select 1 from si6_private.weekly_run_inputs where owner_id=r.owner_id and run_id=p_run) or si6_private.pending_weekly_proposal(r.effective_week) is not null or exists(select 1 from si6_private.weekly_policies where owner_id=r.owner_id and jsonb_array_length(verification_tasks)>0) then raise exception 'run has pending work or is not open'; end if;
 update si6_private.weekly_runs set status='skipped',finished_at=clock_timestamp() where owner_id=r.owner_id and run_id=p_run;
end $$;
-- Abandon releases the open slot without consuming revisions. Next week can review them.
create function si6_private.abandon_weekly_run(p_run uuid) returns void
language plpgsql security definer set search_path='' as $$
begin
 perform pg_catalog.pg_advisory_xact_lock(61020,4);
 update si6_private.weekly_runs r set status='abandoned',finished_at=clock_timestamp() from si6_private.owner_account o where r.owner_id=o.owner_id and r.run_id=p_run and r.status='open';
 if not found then raise exception 'run not open'; end if;
end $$;
-- Return only the six structured preferences, no identities, text, ratings or analysis.
-- A daily issue uses the strategy active by its fixed 10:00 Toronto cutoff.
create function si6_private.daily_weekly_policy(p_date date) returns jsonb
language plpgsql stable security definer set search_path='' as $$
declare p jsonb;
begin
 if p_date is null or p_date>(current_timestamp at time zone 'America/Toronto')::date then raise exception 'invalid issue date'; end if;
 select w.policy into p from si6_private.weekly_policies w join public.si6_weekly_outputs s using(owner_id,version_id) join si6_private.owner_account o using(owner_id)
 where s.kind='strategy' and s.status='active' and s.week_start<=p_date and w.activated_at<=least(current_timestamp,((p_date+time '10:00') at time zone 'America/Toronto'))
 order by s.week_start desc,w.activated_at desc limit 1;
 if p is null or not si6_private.validate_weekly_policy(p) then return si6_private.neutral_policy(); end if;
 return p;
end $$;
revoke all on function si6_private.neutral_policy(),si6_private.validate_weekly_policy(jsonb),si6_private.valid_weekly_text(jsonb,int,boolean),si6_private.validate_weekly_result(jsonb),si6_private.begin_weekly_run(date),si6_private.weekly_run_manifest(uuid),si6_private.pending_weekly_proposal(date),si6_private.weekly_run_snapshot(uuid),si6_private.weekly_run_changes(uuid),si6_private.publish_weekly_run(uuid,jsonb,uuid[]),si6_private.skip_weekly_run(uuid),si6_private.abandon_weekly_run(uuid),si6_private.daily_weekly_policy(date) from public,anon,authenticated;
commit;

-- SI6 one-time upgrade from migration 003 to 006. Run only if 004-006 have NOT been applied.
-- Generated from pinned migrations 004/005/006; alternative to running them separately, never both.
-- All changes and preflight assertions are in one transaction. No machine credentials or activation.
begin;

-- Source: supabase/migrations/004_si6_feedback_journal.sql (blob b50e360f2c033464053bec31e7f0fd6d4a9db7d3)
-- DEV-020B: transactional feedback journal; no network/automation access.
-- Apply once after 003. Baseline captures only currently eligible data, not invented history.
lock table public.si6_issue_assessments, public.si6_annotations, public.si6_weekly_feedback in share row exclusive mode;
create table si6_private.feedback_journal (
  sequence bigint generated always as identity primary key,
  revision_id uuid not null unique default gen_random_uuid(),
  owner_id uuid not null references auth.users(id),
  kind text not null check (kind in ('issue','article','analysis','strategy')),
  target_id text not null check (char_length(target_id) between 1 and 200),
  occurred_at timestamptz not null default clock_timestamp(),
  operation text not null check (operation in ('upsert','delete')),
  feedback jsonb,
  check ((operation='delete' and feedback is null) or
    (operation='upsert' and feedback is not null and jsonb_typeof(feedback)='object'))
);
create index feedback_journal_target on si6_private.feedback_journal(owner_id,kind,target_id,sequence desc);
create index feedback_journal_cutoff on si6_private.feedback_journal(owner_id,occurred_at,sequence);
create table si6_private.feedback_journal_origin (
  singleton boolean primary key default true check(singleton),
  started_at timestamptz not null
);
insert into si6_private.feedback_journal_origin values(true,clock_timestamp());
alter table si6_private.feedback_journal enable row level security;
alter table si6_private.feedback_journal_origin enable row level security;
revoke all on si6_private.feedback_journal,si6_private.feedback_journal_origin from public,anon,authenticated;
revoke all on sequence si6_private.feedback_journal_sequence_seq from public,anon,authenticated;

-- Serialize feedback writes before row locking, including multi-row operations.
-- Single-owner database; use a dedicated two-int advisory lock namespace.
create function si6_private.lock_feedback_writes() returns trigger
language plpgsql security definer set search_path='' as $$
begin
  perform pg_catalog.pg_advisory_xact_lock(61020,4);
  return null;
end $$;

-- Explicit allowlist: no notes, bookmarks, identity metadata, timestamps from client.
-- Normalize whitespace only for emptiness; keep the original meaningful evaluation text.
create function si6_private.eligible_daily(r jsonb) returns jsonb
language sql immutable set search_path='' as $$
 select case when coalesce(r->>'value_score',r->>'technical_depth_score',r->>'comprehension_score',
   case when (r->>'evaluation') ~ '[^[:space:]]' then r->>'evaluation' end) is not null
 then jsonb_build_object('value_score',r->'value_score','technical_depth_score',r->'technical_depth_score',
 'comprehension_score',r->'comprehension_score','evaluation',
 case when (r->>'evaluation') ~ '[^[:space:]]' then r->>'evaluation' end) end
$$;
create function si6_private.eligible_weekly(r jsonb) returns jsonb
language sql immutable set search_path='' as $$
 select case when coalesce(r->>'rating',r->>'disposition',
   case when (r->>'evaluation') ~ '[^[:space:]]' then r->>'evaluation' end) is not null
 then jsonb_build_object('rating',r->'rating','disposition',r->'disposition','evaluation',
 case when (r->>'evaluation') ~ '[^[:space:]]' then r->>'evaluation' end) end
$$;
create function si6_private.capture_feedback_change() returns trigger
language plpgsql security definer set search_path='' as $$
declare
  before_row jsonb; after_row jsonb; identity_row jsonb; prior jsonb; next_value jsonb;
  k text; target text; o uuid;
begin
  if tg_op<>'INSERT' then before_row:=to_jsonb(old); end if;
  if tg_op<>'DELETE' then after_row:=to_jsonb(new); end if;
  identity_row:=coalesce(after_row,before_row);
  o:=(identity_row->>'owner_id')::uuid;
  if not exists(select 1 from si6_private.owner_account where singleton and owner_id=o) then
    raise exception 'feedback owner not bound';
  end if;
  if tg_table_name='si6_issue_assessments' then
    k:='issue'; target:=identity_row->>'report_date';
    if tg_op='UPDATE' and row(old.owner_id,old.report_date) is distinct from row(new.owner_id,new.report_date) then raise exception 'feedback target immutable' using errcode='23514'; end if;
  elsif tg_table_name='si6_annotations' then
    k:='article'; target:=identity_row->>'article_id';
    if tg_op='UPDATE' and row(old.owner_id,old.article_id) is distinct from row(new.owner_id,new.article_id) then raise exception 'feedback target immutable' using errcode='23514'; end if;
  elsif tg_table_name='si6_weekly_feedback' then
    select kind into strict k from public.si6_weekly_targets where owner_id=o and version_id=(identity_row->>'version_id')::uuid and target_key=identity_row->>'target_key';
    target:=(identity_row->>'version_id')||'/'||(identity_row->>'target_key');
  else raise exception 'unsupported feedback table';
  end if;
  if k in ('issue','article') then
    prior:=si6_private.eligible_daily(before_row); next_value:=si6_private.eligible_daily(after_row);
  else
    prior:=si6_private.eligible_weekly(before_row); next_value:=si6_private.eligible_weekly(after_row);
  end if;
  if prior is not distinct from next_value then return null; end if;
  insert into si6_private.feedback_journal(owner_id,kind,target_id,operation,feedback)
  values(o,k,target,case when next_value is null then 'delete' else 'upsert' end,next_value);
  return null;
end $$;

-- Baseline at installation. No use of potentially client-controlled historical updated_at.
insert into si6_private.feedback_journal(owner_id,kind,target_id,occurred_at,operation,feedback)
select a.owner_id,'issue',a.report_date::text,j.started_at,'upsert',si6_private.eligible_daily(to_jsonb(a))
from public.si6_issue_assessments a join si6_private.owner_account o on o.owner_id=a.owner_id cross join si6_private.feedback_journal_origin j
where si6_private.eligible_daily(to_jsonb(a)) is not null;
insert into si6_private.feedback_journal(owner_id,kind,target_id,occurred_at,operation,feedback)
select a.owner_id,'article',a.article_id,j.started_at,'upsert',si6_private.eligible_daily(to_jsonb(a))
from public.si6_annotations a join si6_private.owner_account o on o.owner_id=a.owner_id cross join si6_private.feedback_journal_origin j
where si6_private.eligible_daily(to_jsonb(a)) is not null;
insert into si6_private.feedback_journal(owner_id,kind,target_id,occurred_at,operation,feedback)
select a.owner_id,t.kind,a.version_id::text||'/'||a.target_key,j.started_at,'upsert',si6_private.eligible_weekly(to_jsonb(a))
from public.si6_weekly_feedback a join public.si6_weekly_targets t using(owner_id,version_id,target_key)
join si6_private.owner_account o on o.owner_id=a.owner_id cross join si6_private.feedback_journal_origin j
where si6_private.eligible_weekly(to_jsonb(a)) is not null;
do $$ declare t text; begin
  foreach t in array array['si6_issue_assessments','si6_annotations','si6_weekly_feedback'] loop
    execute format('create trigger si6_journal_lock before insert or update or delete on public.%I for each statement execute function si6_private.lock_feedback_writes()',t);
    execute format('create trigger si6_journal_capture after insert or update or delete on public.%I for each row execute function si6_private.capture_feedback_change()',t);
  end loop;
end $$;

-- Trusted admin-only primitive. Not exposed to owner browser or scheduled agent yet.
-- Cutoff means recorded server event time, not an independently proven commit timestamp.
create function si6_private.feedback_snapshot(p_cutoff timestamptz)
returns table(sequence bigint,revision_id uuid,kind text,target_id text,occurred_at timestamptz,feedback jsonb)
language plpgsql security definer set search_path='' as $$
begin
  perform pg_catalog.pg_advisory_xact_lock(61020,4);
  if p_cutoff is null or p_cutoff>clock_timestamp() or p_cutoff<(select started_at from si6_private.feedback_journal_origin where singleton) then
    raise exception 'cutoff outside captured history';
  end if;
  return query
  select latest.sequence,latest.revision_id,latest.kind,latest.target_id,latest.occurred_at,latest.feedback
  from (
    select distinct on(j.kind,j.target_id) j.sequence,j.revision_id,j.kind,j.target_id,j.occurred_at,j.operation,j.feedback
    from si6_private.feedback_journal j join si6_private.owner_account o on o.owner_id=j.owner_id
    where j.occurred_at<=p_cutoff
    order by j.kind,j.target_id,j.sequence desc
  ) latest where latest.operation='upsert' order by latest.sequence;
end $$;
revoke all on function si6_private.lock_feedback_writes(),si6_private.eligible_daily(jsonb),si6_private.eligible_weekly(jsonb),si6_private.capture_feedback_change(),si6_private.feedback_snapshot(timestamptz) from public,anon,authenticated;

-- Source: supabase/migrations/005_si6_weekly_lifecycle.sql (blob 639fa5ccd15101e1dc6ec7da6714a7f8908be845)
-- DEV-020C: admin-only run pinning, atomic publication/consumption and policy fallback.
-- Apply once after 004. No machine credentials, public RPC or schedule.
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

-- Source: supabase/migrations/006_si6_machine_scopes.sql (blob 0962067c00725757b07db8f6b0dde9d49d1d84cb)
-- DEV-020D: scoped machine RPCs. Default deny: no machine accounts bound by migration.
-- Apply after 005. Keep si6_private outside exposed schemas.
create table si6_private.machine_accounts (
 scope text primary key check(scope in ('weekly','daily')),
 account_id uuid not null unique references auth.users(id)
);
create table si6_private.adaptation_control (
 singleton boolean primary key default true check(singleton),
 paused boolean not null default true,
 changed_at timestamptz not null default clock_timestamp()
);
insert into si6_private.adaptation_control(singleton) values(true);
alter table si6_private.machine_accounts enable row level security;
alter table si6_private.adaptation_control enable row level security;
revoke all on si6_private.machine_accounts,si6_private.adaptation_control from public,anon,authenticated;
create function si6_private.require_machine(p_scope text) returns void
language plpgsql stable security definer set search_path='' as $$
begin
 if p_scope not in ('weekly','daily') or auth.uid() is null or not exists(
 select 1 from si6_private.machine_accounts m where m.scope=p_scope and m.account_id=auth.uid())
 or si6_private.is_owner() then raise exception 'machine scope denied' using errcode='42501'; end if;
end $$;
create function public.si6_adaptation_status() returns boolean
language plpgsql stable security definer set search_path='' as $$
begin
 if not si6_private.is_owner() then raise exception 'owner required' using errcode='42501'; end if;
 return (select paused from si6_private.adaptation_control where singleton);
end $$;
create function public.si6_set_adaptation_paused(p_paused boolean) returns boolean
language plpgsql security definer set search_path='' as $$
begin
 if not si6_private.is_owner() then raise exception 'owner required' using errcode='42501'; end if;
 if p_paused is null then raise exception 'boolean required'; end if;
 perform pg_catalog.pg_advisory_xact_lock(61020,4);
 update si6_private.adaptation_control set paused=p_paused,changed_at=clock_timestamp() where singleton;
 return p_paused;
end $$;
create function public.si6_machine_weekly_begin(p_week date) returns jsonb
language plpgsql security definer set search_path='' as $$
declare r uuid; st text; sid uuid;
begin
 perform si6_private.require_machine('weekly');
 perform pg_catalog.pg_advisory_xact_lock(61020,4);
 if (select paused from si6_private.adaptation_control where singleton) then raise exception 'adaptation paused'; end if;
 -- Roll an unfinished earlier week forward without consuming its feedback.
 -- Any invalid future-week request rolls back this update with the failed begin.
 update si6_private.weekly_runs x set status='abandoned',finished_at=clock_timestamp()
 from si6_private.owner_account o where x.owner_id=o.owner_id and x.status='open' and x.effective_week<p_week;
 r:=si6_private.begin_weekly_run(p_week);
 select status,strategy_id into strict st,sid from si6_private.weekly_runs where run_id=r;
 if st='open' then return si6_private.weekly_run_manifest(r)||jsonb_build_object('status',st); end if;
 return jsonb_build_object('run_id',r,'status',st,'strategy_id',sid);
end $$;
-- Restricted payload: only requested in-window daily targets and pinned latest changes.
-- The weekly adapter independently verifies the public archive and every target.
create function public.si6_machine_weekly_input(p_run uuid,p_issue_dates date[],p_article_ids text[]) returns jsonb
language plpgsql security definer set search_path='' as $$
declare r si6_private.weekly_runs%rowtype; snap jsonb; changes jsonb; pending jsonb; tasks jsonb; payload jsonb; missing_context boolean;
begin
 perform si6_private.require_machine('weekly');
 perform pg_catalog.pg_advisory_xact_lock(61020,4);
 if (select paused from si6_private.adaptation_control where singleton) then raise exception 'adaptation paused'; end if;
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
 return payload;
end $$;
create function public.si6_machine_weekly_publish(p_run uuid,p_result jsonb,p_ack uuid[]) returns uuid
language plpgsql security definer set search_path='' as $$
begin
 perform si6_private.require_machine('weekly');
 perform pg_catalog.pg_advisory_xact_lock(61020,4);
 if (select paused from si6_private.adaptation_control where singleton) then raise exception 'adaptation paused'; end if;
 return si6_private.publish_weekly_run(p_run,p_result,p_ack);
end $$;
create function public.si6_machine_weekly_skip(p_run uuid) returns void
language plpgsql security definer set search_path='' as $$
begin
 perform si6_private.require_machine('weekly');
 perform pg_catalog.pg_advisory_xact_lock(61020,4);
 if (select paused from si6_private.adaptation_control where singleton) then raise exception 'adaptation paused'; end if;
 perform si6_private.skip_weekly_run(p_run);
end $$;
create function public.si6_machine_weekly_abandon(p_run uuid) returns void
language plpgsql security definer set search_path='' as $$
begin
 perform si6_private.require_machine('weekly');
 perform si6_private.abandon_weekly_run(p_run);
end $$;
create function public.si6_machine_daily_policy(p_date date) returns jsonb
language plpgsql stable security definer set search_path='' as $$
begin
 perform si6_private.require_machine('daily');
 if (select paused from si6_private.adaptation_control where singleton) then return si6_private.neutral_policy(); end if;
 return si6_private.daily_weekly_policy(p_date);
end $$;
revoke all on function si6_private.require_machine(text) from public,anon,authenticated;
revoke all on function public.si6_adaptation_status(),public.si6_set_adaptation_paused(boolean),public.si6_machine_weekly_begin(date),public.si6_machine_weekly_input(uuid,date[],text[]),public.si6_machine_weekly_publish(uuid,jsonb,uuid[]),public.si6_machine_weekly_skip(uuid),public.si6_machine_weekly_abandon(uuid),public.si6_machine_daily_policy(date) from public,anon,authenticated;
grant execute on function public.si6_adaptation_status(),public.si6_set_adaptation_paused(boolean),public.si6_machine_weekly_begin(date),public.si6_machine_weekly_input(uuid,date[],text[]),public.si6_machine_weekly_publish(uuid,jsonb,uuid[]),public.si6_machine_weekly_skip(uuid),public.si6_machine_weekly_abandon(uuid),public.si6_machine_daily_policy(date) to authenticated;
create function public.si6_owner_strategy_policy(p_version uuid) returns jsonb
language plpgsql stable security definer set search_path='' as $$
begin
 if not si6_private.is_owner() then raise exception 'owner required' using errcode='42501'; end if;
 return (select policy from si6_private.weekly_policies where owner_id=auth.uid() and version_id=p_version);
end $$;
revoke all on function public.si6_owner_strategy_policy(uuid) from public,anon,authenticated;
grant execute on function public.si6_owner_strategy_policy(uuid) to authenticated;

-- Installation preflight (same assertions as 006_hosted_preflight.sql).
-- Hosted post-installation preflight. Read-only; never creates test feedback or alters authentication.
-- Run after migrations 004, 005 and 006, BEFORE machine binding or enabling adaptation.
do $$ declare t text; sig text; begin
 if (select count(*) from si6_private.owner_account)<>1 then raise exception 'owner binding missing'; end if;
 if (select count(*) from si6_private.feedback_journal_origin)<>1 then raise exception 'journal origin missing'; end if;
 if (select paused from si6_private.adaptation_control where singleton) is distinct from true then raise exception 'adaptation must remain paused during setup'; end if;
 if exists(select 1 from si6_private.machine_accounts) then raise exception 'machine identities already bound; preflight is for initial installation'; end if;
 foreach t in array array['feedback_journal','weekly_runs','weekly_run_inputs','weekly_consumed','weekly_policies','machine_accounts','adaptation_control'] loop
  if not (select relrowsecurity from pg_class where oid=('si6_private.'||t)::regclass) then raise exception 'private RLS disabled'; end if;
  if has_table_privilege('anon','si6_private.'||t,'SELECT') or has_table_privilege('authenticated','si6_private.'||t,'SELECT') then raise exception 'private table access granted'; end if;
 end loop;
 foreach sig in array array['si6_machine_weekly_begin(date)','si6_machine_weekly_input(uuid,date[],text[])','si6_machine_weekly_publish(uuid,jsonb,uuid[])','si6_machine_weekly_skip(uuid)','si6_machine_weekly_abandon(uuid)','si6_machine_daily_policy(date)','si6_adaptation_status()','si6_set_adaptation_paused(boolean)','si6_owner_strategy_policy(uuid)'] loop
  if has_function_privilege('anon','public.'||sig,'EXECUTE') or not has_function_privilege('authenticated','public.'||sig,'EXECUTE') then raise exception 'unexpected RPC grants'; end if;
 end loop;
 if (select count(*) from pg_trigger where not tgisinternal and tgname in ('si6_journal_lock','si6_journal_capture') and tgrelid in ('public.si6_issue_assessments'::regclass,'public.si6_annotations'::regclass,'public.si6_weekly_feedback'::regclass))<>6 then raise exception 'journal trigger missing'; end if;
end $$;

commit;
select 'SI6 004-006 installed; adaptation paused; machine binding pending' as result;

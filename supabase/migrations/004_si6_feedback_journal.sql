-- DEV-020B: transactional feedback journal; no network/automation access.
-- Apply once after 003. Baseline captures only currently eligible data, not invented history.
begin;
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
commit;

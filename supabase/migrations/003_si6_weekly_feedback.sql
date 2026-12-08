-- DEV-019: owner-readable, versioned weekly outputs and optional owner feedback.
-- Apply after 002. No automated writer credentials or production schedule provisioned here.
begin;
create table public.si6_weekly_outputs (
  owner_id uuid not null references auth.users(id),
  version_id uuid not null default gen_random_uuid(),
  kind text not null check (kind in ('analysis','strategy')),
  week_start date not null check (extract(isodow from week_start)=1),
  status text not null check ((kind='analysis' and status='ready') or
    (kind='strategy' and status in ('proposed','active','superseded'))),
  summary text not null check (char_length(btrim(summary)) between 1 and 20000),
  coverage_note text check (char_length(coverage_note)<=4000),
  created_at timestamptz not null default now(),
  primary key(owner_id,version_id),
  unique(owner_id,version_id,kind)
);
create unique index si6_weekly_one_active on public.si6_weekly_outputs(owner_id,week_start)
  where kind='strategy' and status='active';
create table public.si6_weekly_targets (
  owner_id uuid not null,
  version_id uuid not null,
  kind text not null,
  target_key text not null,
  label text not null check (char_length(btrim(label)) between 1 and 200),
  detail text check (char_length(detail)<=4000),
  position integer not null default 0 check (position between 0 and 100),
  primary key(owner_id,version_id,target_key),
  foreign key(owner_id,version_id,kind) references public.si6_weekly_outputs(owner_id,version_id,kind),
  check ((target_key='overall' and position=0) or
    (kind='strategy' and target_key ~ '^adj-[a-z0-9-]{1,80}$' and position>0))
);
create table public.si6_weekly_feedback (
  owner_id uuid not null default auth.uid(),
  version_id uuid not null,
  target_key text not null,
  rating smallint check (rating between 1 and 5),
  evaluation text check (char_length(evaluation)<=20000),
  disposition text check (disposition in ('support','revise','oppose')),
  revision_id uuid not null default gen_random_uuid(),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  primary key(owner_id,version_id,target_key),
  foreign key(owner_id,version_id,target_key) references public.si6_weekly_targets(owner_id,version_id,target_key),
  check ((target_key='overall' and disposition is null) or (target_key<>'overall' and rating is null)),
  check (rating is not null or disposition is not null or nullif(btrim(evaluation),'') is not null)
);
create function si6_private.touch_weekly_feedback() returns trigger
language plpgsql set search_path='' as $$
begin
  new.created_at:=old.created_at;
  new.updated_at:=now();
  if row(new.rating,new.evaluation,new.disposition) is distinct from row(old.rating,old.evaluation,old.disposition) then
    new.revision_id:=gen_random_uuid();
  else new.revision_id:=old.revision_id; end if;
  return new;
end $$;
revoke all on function si6_private.touch_weekly_feedback() from public, anon, authenticated;
create trigger si6_weekly_feedback_touch before update on public.si6_weekly_feedback
for each row execute function si6_private.touch_weekly_feedback();
alter table public.si6_weekly_outputs enable row level security;
alter table public.si6_weekly_targets enable row level security;
alter table public.si6_weekly_feedback enable row level security;
revoke all on public.si6_weekly_outputs,public.si6_weekly_targets,public.si6_weekly_feedback from public,anon,authenticated;
grant select on public.si6_weekly_outputs,public.si6_weekly_targets to authenticated;
grant select,insert,update,delete on public.si6_weekly_feedback to authenticated;
create policy owner_read on public.si6_weekly_outputs for select to authenticated using ((select si6_private.is_owner()) and owner_id=(select auth.uid()));
create policy owner_read on public.si6_weekly_targets for select to authenticated using ((select si6_private.is_owner()) and owner_id=(select auth.uid()));
create policy owner_read on public.si6_weekly_feedback for select to authenticated using ((select si6_private.is_owner()) and owner_id=(select auth.uid()));
create policy owner_insert on public.si6_weekly_feedback for insert to authenticated with check ((select si6_private.is_owner()) and owner_id=(select auth.uid()));
create policy owner_update on public.si6_weekly_feedback for update to authenticated using ((select si6_private.is_owner()) and owner_id=(select auth.uid())) with check ((select si6_private.is_owner()) and owner_id=(select auth.uid()));
create policy owner_delete on public.si6_weekly_feedback for delete to authenticated using ((select si6_private.is_owner()) and owner_id=(select auth.uid()));
-- Prevent retargeting an existing feedback row, and client-supplied metadata on insert.
create function si6_private.guard_weekly_feedback() returns trigger
language plpgsql set search_path='' as $$
begin
  if tg_op='UPDATE' then
    if row(new.owner_id,new.version_id,new.target_key) is distinct from row(old.owner_id,old.version_id,old.target_key) then
      raise exception 'feedback target is immutable' using errcode='23514';
    end if;
  else
    new.revision_id:=gen_random_uuid();
    new.created_at:=now(); new.updated_at:=now();
  end if;
  return new;
end $$;
revoke all on function si6_private.guard_weekly_feedback() from public,anon,authenticated;
create trigger si6_weekly_feedback_guard before insert or update on public.si6_weekly_feedback
for each row execute function si6_private.guard_weekly_feedback();
commit;

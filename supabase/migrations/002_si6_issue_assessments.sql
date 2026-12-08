-- DEV-018: additive private assessment storage. Apply after migration 001.
-- No existing rating is changed; new evaluation text is explicitly eligible for future weekly analysis.
begin;
create table public.si6_issue_assessments (
  owner_id uuid not null default auth.uid() references auth.users(id),
  report_date date not null,
  value_score smallint check (value_score between 1 and 5),
  technical_depth_score smallint check (technical_depth_score between 1 and 5),
  comprehension_score smallint check (comprehension_score between 1 and 5),
  note text check (char_length(note) <= 20000),
  evaluation text check (char_length(evaluation) <= 20000),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  primary key (owner_id, report_date)
);
alter table public.si6_annotations add column evaluation text check (char_length(evaluation) <= 20000);
alter table public.si6_issue_assessments enable row level security;
revoke all on public.si6_issue_assessments from public, anon, authenticated;
grant select, insert, update, delete on public.si6_issue_assessments to authenticated;
create policy owner_read on public.si6_issue_assessments for select to authenticated
  using ((select si6_private.is_owner()) and owner_id = (select auth.uid()));
create policy owner_insert on public.si6_issue_assessments for insert to authenticated
  with check ((select si6_private.is_owner()) and owner_id = (select auth.uid()));
create policy owner_update on public.si6_issue_assessments for update to authenticated
  using ((select si6_private.is_owner()) and owner_id = (select auth.uid()))
  with check ((select si6_private.is_owner()) and owner_id = (select auth.uid()));
create policy owner_delete on public.si6_issue_assessments for delete to authenticated
  using ((select si6_private.is_owner()) and owner_id = (select auth.uid()));
create trigger si6_issue_assessments_touch before update on public.si6_issue_assessments
  for each row execute function si6_private.touch_updated_at();
commit;

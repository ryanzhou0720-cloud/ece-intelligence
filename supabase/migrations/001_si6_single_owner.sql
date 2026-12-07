-- SI6 v4: single-owner private database. Run once in a NEW dedicated Supabase project.
-- No owner is provisioned by this migration; all private access is denied until setup.
begin;
create schema si6_private;
revoke all on schema si6_private from public, anon, authenticated;
create table si6_private.owner_account (
  singleton boolean primary key default true check (singleton),
  owner_id uuid not null unique references auth.users(id)
);
revoke all on si6_private.owner_account from public, anon, authenticated;
alter table si6_private.owner_account enable row level security;

-- Definer function is intentionally in an unexposed schema and returns only a boolean.
create function si6_private.is_owner() returns boolean
language sql stable security definer set search_path = ''
as $$
  select exists (select 1 from si6_private.owner_account
    where singleton and owner_id = (select auth.uid()));
$$;
revoke all on function si6_private.is_owner() from public, anon, authenticated;
grant usage on schema si6_private to authenticated;
grant execute on function si6_private.is_owner() to authenticated;

-- Exposed RPC checks the real owner on the server, without exposing identity.
create function public.si6_is_owner() returns boolean
language sql stable security invoker set search_path = ''
as $$ select si6_private.is_owner(); $$;
revoke all on function public.si6_is_owner() from public, anon, authenticated;
grant execute on function public.si6_is_owner() to authenticated;

create table public.si6_annotations (
  owner_id uuid not null default auth.uid() references auth.users(id),
  article_id text not null check (article_id ~ '^[a-z][a-z0-9._:-]{2,127}$'),
  value_score smallint check (value_score between 1 and 5),
  technical_depth_score smallint check (technical_depth_score between 1 and 5),
  comprehension_score smallint check (comprehension_score between 1 and 5),
  note text check (char_length(note) <= 20000),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  primary key (owner_id, article_id)
);
create table public.si6_bookmarks (
  owner_id uuid not null default auth.uid() references auth.users(id),
  article_id text not null check (article_id ~ '^[a-z][a-z0-9._:-]{2,127}$'),
  created_at timestamptz not null default now(),
  primary key (owner_id, article_id)
);
create table public.si6_watchlist (
  owner_id uuid not null default auth.uid() references auth.users(id),
  target_type text not null check (target_type in ('technology','entity','edge')),
  target_id text not null check (target_id ~ '^[a-z][a-z0-9._:-]{2,127}$'),
  note text check (char_length(note) <= 20000),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  primary key (owner_id, target_type, target_id)
);
create table public.si6_predictions (
  owner_id uuid not null default auth.uid() references auth.users(id),
  prediction_id text not null check (prediction_id ~ '^[a-z][a-z0-9._:-]{2,127}$'),
  statement text not null check (length(trim(statement)) > 0),
  proposed_at timestamptz not null default now(),
  target_date date not null,
  scope text not null check (length(trim(scope)) > 0),
  assumptions text[] not null check (cardinality(assumptions) > 0),
  mechanism text not null check (length(trim(mechanism)) > 0),
  verification_criteria text[] not null check (cardinality(verification_criteria) > 0),
  falsifiers text[] not null check (cardinality(falsifiers) > 0),
  initial_confidence text not null check (initial_confidence in ('high','medium','low')),
  evidence_refs text[] not null check (cardinality(evidence_refs) > 0),
  article_ids text[] not null default '{}',
  primary key (owner_id, prediction_id),
  check (target_date >= (proposed_at at time zone 'America/Toronto')::date)
);
create table public.si6_prediction_updates (
  owner_id uuid not null default auth.uid() references auth.users(id),
  update_id uuid not null default gen_random_uuid(),
  prediction_id text not null,
  recorded_at timestamptz not null default now(),
  evidence_refs text[] not null check (cardinality(evidence_refs) > 0),
  rationale text not null check (length(trim(rationale)) > 0),
  current_confidence text not null check (current_confidence in ('high','medium','low')),
  state text not null check (state in ('proposed','monitoring','supported','weakened','validated','refuted','partially_validated','inconclusive')),
  assessment_of_original_criteria text,
  primary key (owner_id, update_id),
  foreign key (owner_id, prediction_id) references public.si6_predictions(owner_id,prediction_id),
  check (state not in ('validated','refuted','partially_validated','inconclusive')
    or coalesce(length(trim(assessment_of_original_criteria)),0)>0)
);
create index si6_prediction_updates_order on public.si6_prediction_updates(owner_id,prediction_id,recorded_at);
create table public.si6_career_insights (
  owner_id uuid not null default auth.uid() references auth.users(id),
  insight_id uuid not null default gen_random_uuid(),
  prediction_id text not null,
  created_at timestamptz not null default now(),
  implications text not null,
  evidence_refs text[] not null check (cardinality(evidence_refs)>0),
  limitations text not null,
  recommendations text not null,
  hiring_evidence text,
  primary key (owner_id, insight_id),
  foreign key (owner_id,prediction_id) references public.si6_predictions(owner_id,prediction_id)
);
create table public.si6_reviews (
  owner_id uuid not null default auth.uid() references auth.users(id),
  period_type text not null check (period_type in ('month','year')),
  period_start date not null,
  period_end date not null,
  version integer not null check (version > 0),
  created_at timestamptz not null default now(),
  source_bundle_ids text[] not null default '{}',
  coverage jsonb not null check (jsonb_typeof(coverage)='object'),
  content text not null,
  prediction_audit jsonb not null check (jsonb_typeof(prediction_audit)='object'),
  annotation_coverage jsonb not null check (jsonb_typeof(annotation_coverage)='object'),
  primary key (owner_id,period_type,period_start,version),
  check ((period_type='month' and extract(day from period_start)=1 and period_end=(period_start+interval '1 month - 1 day')::date)
    or (period_type='year' and extract(month from period_start)=1 and extract(day from period_start)=1 and period_end=(period_start+interval '1 year - 1 day')::date))
);

-- Only editable records get UPDATE/DELETE. Prediction originals, updates, career insights
-- and reviews are append-only for the browser role; admin operations are out-of-band.
do $$
declare t text;
begin
  foreach t in array array['si6_annotations','si6_bookmarks','si6_watchlist','si6_predictions','si6_prediction_updates','si6_career_insights','si6_reviews']
  loop
    execute format('alter table public.%I enable row level security', t);
    execute format('revoke all on public.%I from public, anon, authenticated',t);
    execute format('grant select, insert on public.%I to authenticated',t);
    execute format('create policy owner_read on public.%I for select to authenticated using ((select si6_private.is_owner()) and owner_id = (select auth.uid()))',t);
    execute format('create policy owner_insert on public.%I for insert to authenticated with check ((select si6_private.is_owner()) and owner_id = (select auth.uid()))',t);
  end loop;
  foreach t in array array['si6_annotations','si6_watchlist']
  loop
    execute format('grant update, delete on public.%I to authenticated',t);
    execute format('create policy owner_update on public.%I for update to authenticated using ((select si6_private.is_owner()) and owner_id = (select auth.uid())) with check ((select si6_private.is_owner()) and owner_id = (select auth.uid()))',t);
    execute format('create policy owner_delete on public.%I for delete to authenticated using ((select si6_private.is_owner()) and owner_id = (select auth.uid()))',t);
  end loop;
  grant delete on public.si6_bookmarks to authenticated;
  create policy owner_delete on public.si6_bookmarks for delete to authenticated using ((select si6_private.is_owner()) and owner_id = (select auth.uid()));
end $$;

create function si6_private.touch_updated_at() returns trigger
language plpgsql security invoker set search_path = ''
as $$ begin new.updated_at := now(); return new; end; $$;
revoke all on function si6_private.touch_updated_at() from public, anon, authenticated;
create trigger si6_annotations_touch before update on public.si6_annotations for each row execute function si6_private.touch_updated_at();
create trigger si6_watchlist_touch before update on public.si6_watchlist for each row execute function si6_private.touch_updated_at();
commit;

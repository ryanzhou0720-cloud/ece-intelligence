-- DEV-020D: scoped machine RPCs. Default deny: no machine accounts bound by migration.
-- Apply after 005. Keep si6_private outside exposed schemas.
begin;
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
commit;

-- Hosted post-installation preflight. Read-only; never creates test feedback or alters authentication.
-- Run after migrations 004, 005 and 006, BEFORE machine binding or enabling adaptation.
begin read only;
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
select 'SI6 004-006 installed; adaptation paused; machine binding pending' as result;
rollback;

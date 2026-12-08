-- DEV-020B database-role and journal checks. Run after 004; rollback all test writes.
begin;
do $$ declare o uuid; a uuid:=gen_random_uuid(); begin
 select owner_id into strict o from si6_private.owner_account;
 perform set_config('si6.test_owner',o::text,true);
 perform set_config('si6.test_article','a-journal-'||replace(gen_random_uuid()::text,'-',''),true);
 perform set_config('si6.test_version',a::text,true);
 perform set_config('si6.test_date','1900-02-05',true);
 if exists(select 1 from public.si6_issue_assessments where report_date=current_setting('si6.test_date')::date)
 or exists(select 1 from si6_private.feedback_journal where kind='issue' and target_id=current_setting('si6.test_date')) then raise exception 'test date already used'; end if;
 insert into public.si6_weekly_outputs(owner_id,version_id,kind,week_start,status,summary) values(o,a,'analysis','1900-02-05','ready','synthetic analysis');
 insert into public.si6_weekly_targets(owner_id,version_id,kind,target_key,label) values(o,a,'analysis','overall','synthetic overall');
 -- Check installation baseline agrees with currently eligible records (not historic reconstruction).
 if exists(select 1 from public.si6_issue_assessments x where x.owner_id=o and si6_private.eligible_daily(to_jsonb(x)) is distinct from
 (select j.feedback from si6_private.feedback_snapshot(clock_timestamp()) j where j.kind='issue' and j.target_id=x.report_date::text))
 then raise exception 'current snapshot mismatch'; end if;
end $$;
set local role anon;
do $$ begin
 begin perform 1 from si6_private.feedback_journal; raise exception 'guest journal access'; exception when insufficient_privilege then null; end;
 begin perform 1 from si6_private.feedback_snapshot(clock_timestamp()); raise exception 'guest snapshot access'; exception when insufficient_privilege then null; end;
end $$;
reset role;
set local role authenticated;
do $$ begin
 perform set_config('request.jwt.claim.sub',current_setting('si6.test_owner'),true);
 perform set_config('request.jwt.claims',jsonb_build_object('sub',current_setting('si6.test_owner'),'role','authenticated')::text,true);
 begin perform 1 from si6_private.feedback_journal; raise exception 'browser journal access'; exception when insufficient_privilege then null; end;
 begin perform 1 from si6_private.feedback_snapshot(clock_timestamp()); raise exception 'browser snapshot access'; exception when insufficient_privilege then null; end;
 insert into public.si6_issue_assessments(report_date,note) values(current_setting('si6.test_date')::date,'synthetic excluded note');
 update public.si6_issue_assessments set value_score=4,evaluation='synthetic first' where report_date=current_setting('si6.test_date')::date;
 -- No-op and note-only edits must not create a revision.
 update public.si6_issue_assessments set note='synthetic excluded change' where report_date=current_setting('si6.test_date')::date;
 update public.si6_issue_assessments set value_score=4 where report_date=current_setting('si6.test_date')::date;
 insert into public.si6_annotations(article_id,evaluation) values(current_setting('si6.test_article'),'synthetic article');
 insert into public.si6_weekly_feedback(version_id,target_key,evaluation) values(current_setting('si6.test_version')::uuid,'overall','synthetic weekly');
 perform set_config('si6.test_cutoff',clock_timestamp()::text,true);
 perform pg_sleep(0.01);
 insert into public.si6_issue_assessments(report_date,value_score,evaluation) values(current_setting('si6.test_date')::date,3,'synthetic second')
 on conflict(owner_id,report_date) do update set value_score=excluded.value_score,evaluation=excluded.evaluation;
 begin
   update public.si6_issue_assessments set value_score=5 where report_date=current_setting('si6.test_date')::date;
   raise exception 'synthetic rollback' using errcode='P0002';
 exception when no_data_found then null; end;
 begin update public.si6_issue_assessments set report_date='1900-02-06' where report_date=current_setting('si6.test_date')::date;
   raise exception 'retarget accepted'; exception when check_violation then null; end;
 update public.si6_issue_assessments set value_score=null,evaluation=null where report_date=current_setting('si6.test_date')::date;
 delete from public.si6_issue_assessments where report_date=current_setting('si6.test_date')::date;
 delete from public.si6_annotations where article_id=current_setting('si6.test_article');
 delete from public.si6_weekly_feedback where version_id=current_setting('si6.test_version')::uuid and target_key='overall';
end $$;
reset role;
do $$ declare d text:=current_setting('si6.test_date'); a text:=current_setting('si6.test_article'); w text:=current_setting('si6.test_version')||'/overall'; c timestamptz:=current_setting('si6.test_cutoff')::timestamptz;
begin
 if (select count(*) from si6_private.feedback_journal where kind='issue' and target_id=d)<>3 then raise exception 'issue revision count'; end if;
 if (select array_agg(operation order by sequence) from si6_private.feedback_journal where kind='issue' and target_id=d)<>array['upsert','upsert','delete'] then raise exception 'journal order'; end if;
 if (select count(*) from si6_private.feedback_journal where kind='article' and target_id=a)<>2 then raise exception 'article journal'; end if;
 if (select count(*) from si6_private.feedback_journal where kind='analysis' and target_id=w)<>2 then raise exception 'weekly journal'; end if;
 if exists(select 1 from si6_private.feedback_journal where target_id in(d,a,w) and (feedback ? 'note' or feedback ? 'owner_id' or feedback->>'value_score'='5')) then raise exception 'excluded or rolled-back data retained'; end if;
 if not exists(select 1 from si6_private.feedback_snapshot(c) where kind='issue' and target_id=d and feedback->>'value_score'='4' and feedback->>'evaluation'='synthetic first') then raise exception 'cutoff issue snapshot'; end if;
 if (select count(*) from si6_private.feedback_snapshot(c) where target_id in(d,a,w))<>3 then raise exception 'cutoff snapshot count'; end if;
 if exists(select 1 from si6_private.feedback_snapshot(clock_timestamp()) where target_id in(d,a,w)) then raise exception 'deleted rows still in current snapshot'; end if;
 if (select count(distinct revision_id) from si6_private.feedback_journal where target_id in(d,a,w))<>7 then raise exception 'revision identity'; end if;
 begin perform 1 from si6_private.feedback_snapshot('1900-01-01'); raise exception 'prebaseline cutoff accepted' using errcode='P0002'; exception when raise_exception then null; end;
 begin perform 1 from si6_private.feedback_snapshot(clock_timestamp()+interval '1 day'); raise exception 'future cutoff accepted' using errcode='P0002'; exception when raise_exception then null; end;
end $$;
select 'DEV-020B journal checks passed; transaction rolled back' as result;
rollback;

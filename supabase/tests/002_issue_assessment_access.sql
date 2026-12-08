-- DEV-018 database-role simulation. Run after 001/002 and owner binding; rolls back.
begin;
do $$ begin
  if (select count(*) from si6_private.owner_account)<>1 then raise exception 'Bind one owner first'; end if;
  if has_table_privilege('anon','public.si6_issue_assessments','SELECT,INSERT,UPDATE,DELETE') then raise exception 'Anonymous privileges'; end if;
  if not (select relrowsecurity from pg_class where oid='public.si6_issue_assessments'::regclass) then raise exception 'RLS disabled'; end if;
  perform set_config('si6.test_owner',(select owner_id::text from si6_private.owner_account),true);
  perform set_config('si6.test_other',gen_random_uuid()::text,true);
  -- Isolated date; test transaction rolls back. Fail rather than overwrite existing data.
  perform set_config('si6.test_date','1900-01-01',true);
  perform set_config('si6.test_article','a-si6-018-'||replace(gen_random_uuid()::text,'-',''),true);
  if exists(select 1 from public.si6_issue_assessments where report_date=current_setting('si6.test_date')::date) then raise exception 'Test date already used'; end if;
end $$;
set local role anon;
do $$ begin
  begin perform 1 from public.si6_issue_assessments; raise exception 'Anon read allowed'; exception when insufficient_privilege then null; end;
  begin insert into public.si6_issue_assessments(report_date) values ('1900-01-01'); raise exception 'Anon write allowed'; exception when insufficient_privilege then null; end;
end $$;
reset role;
set local role authenticated;
do $$ begin
  perform set_config('request.jwt.claim.sub',current_setting('si6.test_owner'),true);
  perform set_config('request.jwt.claims',jsonb_build_object('sub',current_setting('si6.test_owner'),'role','authenticated')::text,true);
  insert into public.si6_issue_assessments(report_date,value_score,note,evaluation) values(current_setting('si6.test_date')::date,4,'synthetic private','synthetic weekly');
  insert into public.si6_issue_assessments(report_date,technical_depth_score) values(current_setting('si6.test_date')::date,3)
    on conflict(owner_id,report_date) do update set technical_depth_score=excluded.technical_depth_score;
  if not exists(select 1 from public.si6_issue_assessments where report_date=current_setting('si6.test_date')::date and value_score=4 and technical_depth_score=3 and comprehension_score is null and note='synthetic private' and evaluation='synthetic weekly') then raise exception 'Owner roundtrip'; end if;
  update public.si6_issue_assessments set value_score=null,technical_depth_score=null where report_date=current_setting('si6.test_date')::date;
  begin update public.si6_issue_assessments set value_score=6 where report_date=current_setting('si6.test_date')::date; raise exception 'Invalid score accepted'; exception when check_violation then null; end;
  begin update public.si6_issue_assessments set evaluation=repeat('x',20001) where report_date=current_setting('si6.test_date')::date; raise exception 'Oversize accepted'; exception when check_violation then null; end;
  insert into public.si6_annotations(article_id,evaluation) values(current_setting('si6.test_article'),'synthetic article evaluation');
  insert into public.si6_bookmarks(article_id) values(current_setting('si6.test_article')) on conflict do nothing;
  delete from public.si6_annotations where article_id=current_setting('si6.test_article');
  if not exists(select 1 from public.si6_bookmarks where article_id=current_setting('si6.test_article')) then raise exception 'Bookmark not independent'; end if;
end $$;
reset role;
set local role authenticated;
do $$ begin
  perform set_config('request.jwt.claim.sub',current_setting('si6.test_other'),true);
  perform set_config('request.jwt.claims',jsonb_build_object('sub',current_setting('si6.test_other'),'role','authenticated')::text,true);
  if exists(select 1 from public.si6_issue_assessments where report_date=current_setting('si6.test_date')::date) then raise exception 'Nonowner read allowed'; end if;
  begin insert into public.si6_issue_assessments(owner_id,report_date) values(current_setting('si6.test_owner')::uuid,'1900-01-02'); raise exception 'Nonowner insert allowed'; exception when insufficient_privilege then null; end;
  update public.si6_issue_assessments set note='unauthorized' where report_date=current_setting('si6.test_date')::date;
  if found then raise exception 'Nonowner update allowed'; end if;
  delete from public.si6_issue_assessments where report_date=current_setting('si6.test_date')::date;
  if found then raise exception 'Nonowner delete allowed'; end if;
end $$;
reset role;
set local role authenticated;
do $$ begin
  perform set_config('request.jwt.claim.sub',current_setting('si6.test_owner'),true);
  perform set_config('request.jwt.claims',jsonb_build_object('sub',current_setting('si6.test_owner'),'role','authenticated')::text,true);
  if not exists(select 1 from public.si6_issue_assessments where report_date=current_setting('si6.test_date')::date and value_score is null and technical_depth_score is null and note='synthetic private' and evaluation='synthetic weekly') then raise exception 'Owner record changed'; end if;
  delete from public.si6_issue_assessments where report_date=current_setting('si6.test_date')::date;
  if not found then raise exception 'Owner delete denied'; end if;
  delete from public.si6_bookmarks where article_id=current_setting('si6.test_article');
  if not found then raise exception 'Bookmark delete denied'; end if;
end $$;
reset role;
select 'DEV-018 database-role checks passed; transaction rolled back' as result;
rollback;

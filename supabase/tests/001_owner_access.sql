-- Run only after provisioning the single owner in a dedicated test/development project.
-- Database-level role simulation; no changes survive the final ROLLBACK.
-- Real HTTPS API tests still required before production.
begin;
do $$
declare t text;
begin
  if (select count(*) from si6_private.owner_account) <> 1 then
    raise exception 'Provision exactly one owner before running the test';
  end if;
  foreach t in array array['si6_annotations','si6_bookmarks','si6_watchlist','si6_predictions','si6_prediction_updates','si6_career_insights','si6_reviews']
  loop
    if has_table_privilege('anon','public.'||t,'SELECT,INSERT,UPDATE,DELETE') then
      raise exception 'Anonymous table privileges detected: %',t;
    end if;
    if not exists (select 1 from pg_class c join pg_namespace n on n.oid=c.relnamespace where n.nspname='public' and c.relname=t and c.relrowsecurity) then
      raise exception 'RLS disabled: %',t;
    end if;
  end loop;
  foreach t in array array['si6_predictions','si6_prediction_updates','si6_career_insights','si6_reviews']
  loop
    if has_table_privilege('authenticated','public.'||t,'UPDATE,DELETE,TRUNCATE') then
      raise exception 'Append-only privileges violated: %',t;
    end if;
  end loop;
  if has_function_privilege('anon','public.si6_is_owner()','EXECUTE') then raise exception 'Anonymous owner RPC allowed'; end if;
  if has_table_privilege('authenticated','si6_private.owner_account','SELECT,INSERT,UPDATE,DELETE') then raise exception 'Owner registry exposed'; end if;
  perform set_config('si6.test_owner',(select owner_id::text from si6_private.owner_account),true);
  perform set_config('si6.test_other',gen_random_uuid()::text,true);
  perform set_config('si6.test_article','a-si6-security-test-'||replace(gen_random_uuid()::text,'-',''),true);
end $$;
set local role anon;
do $$ begin
  begin
    perform 1 from public.si6_annotations;
    raise exception 'Anonymous read unexpectedly succeeded';
  exception when insufficient_privilege then null;
  end;
end $$;
reset role;

-- Simulate the actual owner. Do not output UUID, claims, or private row contents.
set local role authenticated;
do $$ begin
  perform set_config('request.jwt.claim.sub',current_setting('si6.test_owner'),true);
  perform set_config('request.jwt.claims',jsonb_build_object('sub',current_setting('si6.test_owner'),'role','authenticated')::text,true);
  if not public.si6_is_owner() then raise exception 'Owner denied'; end if;
  insert into public.si6_annotations(article_id,value_score) values (current_setting('si6.test_article'),4);
  if not exists (select 1 from public.si6_annotations where article_id=current_setting('si6.test_article') and value_score=4 and technical_depth_score is null and comprehension_score is null) then raise exception 'Optional rating roundtrip failed'; end if;
  update public.si6_annotations set value_score=null, note='synthetic test' where article_id=current_setting('si6.test_article');
  if not exists (select 1 from public.si6_annotations where article_id=current_setting('si6.test_article') and value_score is null and note='synthetic test') then raise exception 'Clear rating failed'; end if;
  begin
    update public.si6_annotations set value_score=0 where article_id=current_setting('si6.test_article');
    raise exception 'Invalid rating accepted';
  exception when check_violation then null;
  end;
end $$;
reset role;

-- Simulate a signed-in non-owner without creating a second real user.
set local role authenticated;
do $$ begin
  perform set_config('request.jwt.claim.sub',current_setting('si6.test_other'),true);
  perform set_config('request.jwt.claims',jsonb_build_object('sub',current_setting('si6.test_other'),'role','authenticated')::text,true);
  if public.si6_is_owner() then raise exception 'Non-owner granted owner access'; end if;
  if exists(select 1 from public.si6_annotations where article_id=current_setting('si6.test_article')) then raise exception 'Non-owner read leaked'; end if;
  begin
    insert into public.si6_annotations(owner_id,article_id) values(current_setting('si6.test_owner')::uuid,current_setting('si6.test_article')||'-other');
    raise exception 'Non-owner write unexpectedly succeeded';
  exception when insufficient_privilege then null;
  end;
  update public.si6_annotations set note='unauthorized' where article_id=current_setting('si6.test_article');
  if found then raise exception 'Non-owner update succeeded'; end if;
  delete from public.si6_annotations where article_id=current_setting('si6.test_article');
  if found then raise exception 'Non-owner delete succeeded'; end if;
end $$;
reset role;

set local role authenticated;
do $$ begin
  perform set_config('request.jwt.claim.sub',current_setting('si6.test_owner'),true);
  perform set_config('request.jwt.claims',jsonb_build_object('sub',current_setting('si6.test_owner'),'role','authenticated')::text,true);
  if not exists(select 1 from public.si6_annotations where article_id=current_setting('si6.test_article') and note='synthetic test') then raise exception 'Owner record changed'; end if;
  delete from public.si6_annotations where article_id=current_setting('si6.test_article');
  if not found then raise exception 'Owner delete failed'; end if;
end $$;
reset role;
select 'SI6 simulated owner / guest / non-owner checks passed; transaction rolled back' as result;
rollback;

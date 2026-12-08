-- DEV-019 isolated database-role regression. Run after 001/002/003. Always rollback.
begin;
do $$ declare o uuid; a uuid:=gen_random_uuid(); s uuid:=gen_random_uuid(); s2 uuid:=gen_random_uuid(); begin
 select owner_id into strict o from si6_private.owner_account;
 perform set_config('si6.test_owner',o::text,true);
 perform set_config('si6.test_other',gen_random_uuid()::text,true);
 perform set_config('si6.test_analysis',a::text,true);
 perform set_config('si6.test_strategy',s::text,true);
 perform set_config('si6.test_old',s2::text,true);
 insert into public.si6_weekly_outputs(owner_id,version_id,kind,week_start,status,summary) values
 (o,a,'analysis','1900-01-01','ready','synthetic analysis'),
 (o,s,'strategy','1900-01-08','active','synthetic strategy'),
 (o,s2,'strategy','1900-01-08','superseded','synthetic old strategy');
 insert into public.si6_weekly_targets(owner_id,version_id,kind,target_key,label,position) values
 (o,a,'analysis','overall','analysis',0),(o,s,'strategy','overall','strategy',0),
 (o,s,'strategy','adj-1','adjustment',1),(o,s2,'strategy','overall','old strategy',0);
 begin insert into public.si6_weekly_outputs(owner_id,kind,week_start,status,summary) values(o,'strategy','1900-01-08','active','duplicate'); raise exception 'Duplicate active strategy'; exception when unique_violation then null; end;
end $$;
set local role anon;
do $$ begin
 begin perform 1 from public.si6_weekly_outputs; raise exception 'Anon output read'; exception when insufficient_privilege then null; end;
 begin perform 1 from public.si6_weekly_feedback; raise exception 'Anon feedback read'; exception when insufficient_privilege then null; end;
end $$;
reset role;
set local role authenticated;
do $$ declare a uuid:=current_setting('si6.test_analysis')::uuid; s uuid:=current_setting('si6.test_strategy')::uuid; oldv uuid:=current_setting('si6.test_old')::uuid; rev uuid; begin
 perform set_config('request.jwt.claim.sub',current_setting('si6.test_owner'),true);
 perform set_config('request.jwt.claims',jsonb_build_object('sub',current_setting('si6.test_owner'),'role','authenticated')::text,true);
 if (select count(*) from public.si6_weekly_outputs where version_id in(a,s,oldv))<>3 then raise exception 'Owner output read failed'; end if;
 begin update public.si6_weekly_outputs set summary='unauthorized' where version_id=a; raise exception 'Owner may edit generated output'; exception when insufficient_privilege then null; end;
 begin delete from public.si6_weekly_targets where version_id=s; raise exception 'Owner may delete targets'; exception when insufficient_privilege then null; end;
 insert into public.si6_weekly_feedback(version_id,target_key,evaluation) values(a,'overall','synthetic comment') returning revision_id into rev;
 update public.si6_weekly_feedback set rating=4 where version_id=a and target_key='overall';
 if exists(select 1 from public.si6_weekly_feedback where version_id=a and revision_id=rev) then raise exception 'revision not changed'; end if;
 insert into public.si6_weekly_feedback(version_id,target_key,disposition) values(s,'adj-1','revise');
 insert into public.si6_weekly_feedback(version_id,target_key,rating) values(oldv,'overall',2);
 if (select count(*) from public.si6_weekly_feedback where version_id in(a,s,oldv))<>3 then raise exception 'feedback isolation'; end if;
 begin insert into public.si6_weekly_feedback(version_id,target_key,rating) values(s,'adj-missing',4); raise exception 'Missing target accepted'; exception when foreign_key_violation or check_violation then null; end;
 begin insert into public.si6_weekly_feedback(version_id,target_key,evaluation) values(s,'adj-missing','test'); raise exception 'Missing target accepted'; exception when foreign_key_violation then null; end;
 begin update public.si6_weekly_feedback set rating=6 where version_id=a; raise exception 'Invalid rating accepted'; exception when check_violation then null; end;
 begin update public.si6_weekly_feedback set version_id=s,target_key='overall' where version_id=a; raise exception 'Retarget accepted'; exception when check_violation then null; end;
 delete from public.si6_weekly_feedback where version_id=s and target_key='adj-1';
 if not found then raise exception 'Delete denied'; end if;
end $$;
reset role;
set local role authenticated;
do $$ begin
 perform set_config('request.jwt.claim.sub',current_setting('si6.test_other'),true);
 perform set_config('request.jwt.claims',jsonb_build_object('sub',current_setting('si6.test_other'),'role','authenticated')::text,true);
 if exists(select 1 from public.si6_weekly_outputs) or exists(select 1 from public.si6_weekly_targets) or exists(select 1 from public.si6_weekly_feedback) then raise exception 'Nonowner read'; end if;
 begin insert into public.si6_weekly_feedback(owner_id,version_id,target_key,rating) values(current_setting('si6.test_owner')::uuid,current_setting('si6.test_strategy')::uuid,'overall',3); raise exception 'Nonowner write'; exception when insufficient_privilege then null; end;
 update public.si6_weekly_feedback set rating=1;
 if found then raise exception 'Nonowner update'; end if;
 delete from public.si6_weekly_feedback;
 if found then raise exception 'Nonowner delete'; end if;
end $$;
reset role;
select 'DEV-019 weekly database-role checks passed; transaction rolled back' as result;
rollback;

begin;
select plan(8);

-- grant update ("group") on public.profiles to authenticated;

-- Setup as postgres (RLS bypassed): users A, B, admin
insert into auth.users (id, email) values
                                     ('aaaaaaaa-0000-0000-0000-000000000001', 'a@test.local'),
                                     ('bbbbbbbb-0000-0000-0000-000000000002', 'b@test.local'),
                                     ('cccccccc-0000-0000-0000-000000000003', 'admin@test.local');
update public.profiles set "group" = 'ADMIN'
where id = 'cccccccc-0000-0000-0000-000000000003';


-- 1. anon SELECT profiles -> error 42501
set local role anon;
select throws_ok(
         $$ select * from public.profiles $$,
         '42501', null,
         'Anon cannot read profiles'
       );

-- user A
reset role;
set local role authenticated;
set local request.jwt.claim.sub = 'aaaaaaaa-0000-0000-0000-000000000001';

-- 2. A SELECT profiles -> only A's profile
select results_eq(
         $$ select id from public.profiles where id in ('aaaaaaaa-0000-0000-0000-000000000001', 'bbbbbbbb-0000-0000-0000-000000000002') $$,
         $$ values ('aaaaaaaa-0000-0000-0000-000000000001'::uuid) $$,
         'User A sees only own profile'
       );
-- 3. A UPDATE own full_name -> 1 row (results_eq + returning 1)
select results_eq(
         $$ update public.profiles set full_name = 'New Name' where id = 'aaaaaaaa-0000-0000-0000-000000000001' returning 1 $$,
         $$ values (1) $$,
         'User A can update own profile'
       );
-- 4. A UPDATE B's full_name -> 0 rows (is_empty + returning 1)
select is_empty(
         $$ update public.profiles set full_name = 'New Name' where id = 'bbbbbbbb-0000-0000-0000-000000000002' returning 1 $$,
         'User A cannot update B profile'
       );
-- 5. A UPDATE own group -> error 42501
select throws_ok(
         $$ update public.profiles set "group" = 'ADMIN' where id = 'aaaaaaaa-0000-0000-0000-000000000001' returning 1 $$,
         '42501', null,
         'User A cannot update own group'
       );
-- 6. A INSERT new profile -> error 42501
select throws_ok(
         $$ insert into public.profiles (id, full_name) values (gen_random_uuid(), 'New User') $$,
         '42501', null,
         'User A cannot insert new profile'
       );
-- 7. A DELETE own profile -> error 42501
select throws_ok(
         $$ delete from public.profiles where id = 'aaaaaaaa-0000-0000-0000-000000000001' returning 1 $$,
         '42501', null,
         'User A cannot delete own profile'
       );

-- admin
set local request.jwt.claim.sub = 'cccccccc-0000-0000-0000-000000000003';
-- 8. admin SELECT profiles A & B -> 0 rows (results_eq + count(*), values (0::bigint))
select results_eq(
         $$ select count(*) from public.profiles where id in ('aaaaaaaa-0000-0000-0000-000000000001', 'bbbbbbbb-0000-0000-0000-000000000002') $$,
         $$ values (0::bigint) $$,
         'Admin does not see other profiles'
       );

select * from finish();
rollback;

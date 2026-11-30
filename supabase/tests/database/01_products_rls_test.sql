begin;
select plan(8);   -- number of checks; mismatch = test failed (red)

-- create policy tmp_hole on public.products for update to authenticated using (true); -- uncomment to prove the tests catch a hole

-- Setup as postgres (RLS bypassed)
insert into auth.users (id, email) values
                                     ('11111111-1111-1111-1111-111111111111', 'user@test.local'),
                                     ('22222222-2222-2222-2222-222222222222', 'admin@test.local');
update public.profiles set "group" = 'ADMIN'
where id = '22222222-2222-2222-2222-222222222222';
insert into public.products (name, price) values ('Test pizza', 10);

-- anon
set local role anon;
-- 1. anon SELECT -> error 42501
select throws_ok(
         $$ select * from public.products $$,
         '42501', null,
         'Anon cannot read products'
       );

-- user
reset role;
set local role authenticated;
set local request.jwt.claim.sub = '11111111-1111-1111-1111-111111111111';

-- 2. user SELECT -> at least 1 row
select isnt_empty(
         $$ select 1 from public.products where name = 'Test pizza' $$,
         'User can read products'
       );
-- 3. user INSERT -> error 42501
select throws_ok(
         $$ insert into public.products (name, price) values ('New pizza', 10) $$,
         '42501', null,
         'User cannot insert product'
       );
-- 4. user UPDATE price 'Test pizza' -> 0 rows (is_empty + returning 1)
select is_empty(
         $$ update public.products set price = 20 where name = 'Test pizza' returning 1 $$,
         'User cannot update product'
       );
-- 5. user DELETE -> 0 rows
select is_empty(
         $$ delete from public.products where name = 'Test pizza' returning 1 $$,
         'User cannot delete product'
       );

-- admin
set local request.jwt.claim.sub = '22222222-2222-2222-2222-222222222222';
-- 6. admin INSERT -> lives_ok
select lives_ok(
         $$ insert into public.products (name, price) values ('New pizza', 10) $$,
         'Admin can insert product'
       );
-- 7. admin UPDATE price -> 1 row (results_eq + returning 1)
select results_eq(
         $$ update public.products set price = 20 where name = 'New pizza' returning 1 $$,
         $$ values (1) $$,
         'Admin updates exactly one product'
       );
-- 8. admin DELETE -> 1 row (results_eq + returning 1)
select results_eq(
         $$ delete from public.products where name = 'New pizza' returning 1 $$,
         $$ values (1) $$,
         'Admin removes exactly one product'
       );

select * from finish();
rollback;

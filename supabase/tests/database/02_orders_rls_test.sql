begin;
select plan(10);

-- grant update on public.orders to authenticated;
-- create policy tmp_hole on public.orders for select to authenticated using (true);
-- create policy tmp_hole on public.order_items for select to authenticated using (true);

-- Setup as postgres (RLS bypassed): users A, B, admin; one order each for A and B
insert into auth.users (id, email) values
                                     ('aaaaaaaa-0000-0000-0000-000000000001', 'a@test.local'),
                                     ('bbbbbbbb-0000-0000-0000-000000000002', 'b@test.local'),
                                     ('cccccccc-0000-0000-0000-000000000003', 'admin@test.local');
update public.profiles set "group" = 'ADMIN'
where id = 'cccccccc-0000-0000-0000-000000000003';

insert into public.products (name, price) values ('Orders test pizza', 10);
insert into public.orders (id, user_id) values
                                          (900001, 'aaaaaaaa-0000-0000-0000-000000000001'),
                                          (900002, 'bbbbbbbb-0000-0000-0000-000000000002');
insert into public.order_items (order_id, product_id)
select o, (select id from public.products where name = 'Orders test pizza')
from unnest(array[900001, 900002]) as o;

-- 1. anon SELECT orders -> error 42501
set local role anon;
select throws_ok(
         $$ select * from public.orders $$,
         '42501', null,
         'Anon cannot read orders'
       );

-- user A
reset role;
set local role authenticated;
set local request.jwt.claim.sub = 'aaaaaaaa-0000-0000-0000-000000000001';

-- 2. A SELECT orders -> only 900001
select results_eq(
         $$ select id from public.orders where id in (900001, 900002) $$,
         $$ values (900001::bigint) $$,
         'User A sees only own order'
       );

-- 3. A SELECT order_items of both orders -> only items of 900001
--    (results_eq, select order_id ..., values (900001::bigint))
select results_eq(
         $$ select order_id from public.order_items where order_id in (900001, 900002) $$,
         $$ values (900001::bigint) $$,
         'User A sees only own order items'
       );
-- 4. A INSERT into orders (user_id = A) -> error 42501
select throws_ok(
         $$ insert into public.orders (user_id) values ('aaaaaaaa-0000-0000-0000-000000000001'::uuid) $$,
         '42501', null,
         'User cannot insert order'
       );
-- 5. A UPDATE own order status -> error 42501 (not 0 rows: there is no UPDATE grant)
select throws_ok(
         $$ update public.orders set status = 'Delivered' where id = 900001 $$,
         '42501', null,
         'User cannot update own order status'
       );
-- 6. A DELETE own order -> error 42501
select throws_ok(
         $$ delete from public.orders where id = 900001 $$,
         '42501', null,
         'User cannot delete own order'
       );
-- 7. A INSERT into order_items for own order 900001 -> error 42501
select throws_ok(
         $$ insert into public.order_items (order_id, product_id) values (900001::bigint, (select id from public.products where name = 'Orders test pizza')) $$,
         '42501', null,
         'User cannot insert order item to own order'
       );
-- admin
set local request.jwt.claim.sub = 'cccccccc-0000-0000-0000-000000000003';
-- 8. admin SELECT orders 900001, 900002 -> both (results_eq + count(*), values (2::bigint))
select results_eq(
         $$ select count(*) from public.orders where id in (900001, 900002) $$,
         $$ values (2::bigint) $$,
         'Admin sees both orders'
       );
-- 9. admin SELECT their order_items -> both
select results_eq(
         $$ select count(*) from public.order_items where order_id in (900001, 900002) $$,
         $$ values (2::bigint) $$,
         'Admin sees both order items'
       );
-- 10. admin UPDATE order status -> error 42501 (even admin: status goes through the Edge Function)
select throws_ok(
         $$ update public.orders set status = 'Delivered' where id = 900001 $$,
         '42501', null,
         'Admin cannot update order status'
       );

select * from finish();
rollback;

begin;
select plan(7);

set local storage.allow_delete_query = 'true';  -- see "trap 1"
-- Holes: uncomment one at a time, expect the listed checks to fail
-- create policy tmp_hole on storage.objects for delete to authenticated using (true);                    -- 2
-- create policy tmp_hole on storage.objects for insert to authenticated with check (true);               -- 1, 5
-- create policy tmp_hole on storage.objects for update to authenticated using (true) with check (true);  -- 3, 7

-- Setup as postgres: user A, admin, two existing images
insert into auth.users (id, email) values
                                     ('aaaaaaaa-0000-0000-0000-000000000001', 'a@test.local'),
                                     ('cccccccc-0000-0000-0000-000000000003', 'admin@test.local');
update public.profiles set "group" = 'ADMIN'
where id = 'cccccccc-0000-0000-0000-000000000003';

insert into storage.objects (bucket_id, name) values
                                                ('product-images', 'existing.png'),
                                                ('product-images', 'admin-existing.png');

-- user A
set local role authenticated;
set local request.jwt.claim.sub = 'aaaaaaaa-0000-0000-0000-000000000001';
-- 1. INSERT into product-images -> error 42501
select throws_ok(
         $$ insert into storage.objects (bucket_id, name) values ('product-images', 'user.png') $$,
         '42501', null,
         'User cannot insert image in product-images'
       );

-- 2. DELETE existing.png -> 0 rows
select is_empty(
         $$ delete from  storage.objects where bucket_id = 'product-images' and name = 'existing.png' returning 1 $$,
         'User cannot delete product images'
       );

-- 3. UPDATE existing.png name -> 0 rows
select is_empty(
         $$ update storage.objects set name = 'New Name' where bucket_id = 'product-images' and name = 'existing.png' returning 1 $$,
         'User cannot update image name'
       );

-- admin
set local request.jwt.claim.sub = 'cccccccc-0000-0000-0000-000000000003';
-- 4. INSERT into product-images 'admin.png' -> lives_ok
select lives_ok(
         $$ insert into storage.objects (bucket_id, name) values ('product-images', 'admin.png') $$,
         'Admins can upload product images'
       );
-- 5. INSERT into bucket 'avatars' -> error 42501
select throws_ok(
         $$ insert into storage.objects (bucket_id, name) values ('avatars', 'admin_avatar.png') $$,
         '42501', null,
         'Admin cannot insert image in avatars'
       );
-- 6. DELETE admin.png -> exactly 1 row
select results_eq(
         $$ delete from storage.objects where bucket_id = 'product-images' and name = 'admin.png'  returning 1 $$,
         $$ values (1) $$,
         'Admins can delete product images'
       );
-- 7. UPDATE admin-existing.png name -> 0 rows (no UPDATE policy; upsert would fail)
select is_empty(
         $$ update storage.objects set name = 'admin-renamed.png' where bucket_id = 'product-images' and name = 'admin-existing.png' returning 1 $$,
         'Admin cannot update image name (no UPDATE policy)'
       );

select * from finish();
rollback;

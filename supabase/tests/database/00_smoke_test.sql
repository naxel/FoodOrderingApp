begin;
select plan(2);

select has_table('public', 'products', 'products table exists');
select ok(
         (select relrowsecurity from pg_class where oid = 'public.products'::regclass),
  'RLS is enabled on products'
);

select * from finish();
rollback;

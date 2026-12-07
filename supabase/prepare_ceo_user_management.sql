-- C:\Users\Melody\Documents\ENY-OS\supabase\prepare_ceo_user_management.sql
-- Run after 0001_init_rbac.sql. This enables CEO account management; it does not
-- create Auth users or assign roles to individual accounts.
begin;

do $$
begin
  if to_regclass('public.roles') is null
    or to_regclass('public.permissions') is null
    or to_regclass('public.role_permissions') is null then
    raise exception 'RBAC tables are missing. Apply 0001_init_rbac.sql first.';
  end if;

  if not exists (
    select 1
    from public.roles
    where name = 'ceo'
  ) then
    raise exception 'The ceo role is missing. Apply 0001_init_rbac.sql first.';
  end if;
end
$$;

insert into public.permissions (scope)
values ('users:manage')
on conflict (scope) do nothing;

insert into public.role_permissions (role_id, permission_id)
select r.id, p.id
from public.roles r
join public.permissions p on p.scope = 'users:manage'
where r.name = 'ceo'
on conflict do nothing;

commit;

select r.name as role, p.scope as permission
from public.roles r
join public.role_permissions rp on rp.role_id = r.id
join public.permissions p on p.id = rp.permission_id
where r.name = 'ceo'
  and p.scope = 'users:manage';

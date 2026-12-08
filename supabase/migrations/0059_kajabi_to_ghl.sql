-- /home/obed/Documents/Eny_consulting/Eny_consulting/supabase/migrations/0059_kajabi_to_ghl.sql

insert into permissions (scope)
values ('payments:ghl:read')
on conflict (scope) do nothing;

insert into role_permissions (role_id, permission_id)
select r.id, p.id
from roles r
cross join permissions p
where r.name in ('customer_success', 'programs_manager', 'business_support', 'ceo')
  and p.scope = 'payments:ghl:read'
on conflict do nothing;

delete from role_permissions rp
using roles r, permissions p
where rp.role_id = r.id
  and rp.permission_id = p.id
  and r.name in ('customer_success', 'programs_manager', 'business_support', 'ceo')
  and p.scope = 'payments:kajabi:read';

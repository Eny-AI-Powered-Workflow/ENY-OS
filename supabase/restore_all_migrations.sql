-- C:\Users\Melody\Documents\ENY-OS\supabase\restore_all_migrations.sql
-- Generated from numbered files in supabase/migrations; apply only to a new, empty Supabase project.
BEGIN;

-- ===== 0001_init_rbac.sql =====
-- /home/obed/Documents/Eny_consulting/supabase/migrations/0001_init_rbac.sql

create table if not exists roles (
  id uuid primary key default gen_random_uuid(),
  name text unique not null
);

create table if not exists permissions (
  id uuid primary key default gen_random_uuid(),
  scope text unique not null
);

create table if not exists role_permissions (
  role_id uuid references roles(id) on delete cascade,
  permission_id uuid references permissions(id) on delete cascade,
  primary key (role_id, permission_id)
);

create table if not exists user_roles (
  user_id uuid references auth.users(id) on delete cascade,
  role_id uuid references roles(id) on delete cascade,
  primary key (user_id, role_id)
);

create table if not exists audit_logs (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null,
  permission_scope text not null,
  granted boolean not null,
  path text not null,
  created_at timestamptz not null default now()
);

-- Seed roles matching the org chart in the AI Transformation brief
insert into roles (name) values
  ('ceo'), ('programs_manager'), ('customer_success'),
  ('business_support'), ('executive_assistant'), ('enrollment'),
  ('developer')
on conflict (name) do nothing;

insert into permissions (scope) values
  ('leads:read'), ('leads:write'),
  ('pipeline:read'),
  ('agents:trigger'), ('agents:configure'),
  ('students:read'), ('students:write')
on conflict (scope) do nothing;

-- CEO gets everything; wire the rest as each module ships
insert into role_permissions (role_id, permission_id)
select r.id, p.id from roles r, permissions p where r.name = 'ceo'
on conflict do nothing;

insert into role_permissions (role_id, permission_id)
select r.id, p.id from roles r, permissions p
where r.name = 'enrollment' and p.scope in ('leads:read', 'leads:write', 'pipeline:read')
on conflict do nothing;

-- Row Level Security
alter table audit_logs enable row level security;

create policy "ceo sees all audit logs"
on audit_logs for select
using (
  exists (
    select 1 from user_roles ur join roles r on r.id = ur.role_id
    where ur.user_id = auth.uid() and r.name = 'ceo'
  )
);

-- ===== 0002_agent_logs.sql =====
-- agent_logs table to track n8n workflow executions
CREATE TABLE IF NOT EXISTS agent_logs (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  workflow_name TEXT NOT NULL,
  input_data JSONB NOT NULL,
  output_data JSONB,
  status TEXT NOT NULL, -- 'success', 'error', 'running'
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

-- Enable Row Level Security
ALTER TABLE agent_logs ENABLE ROW LEVEL SECURITY;

-- Add user_id column if it doesn't exist
DO $$
BEGIN
    IF NOT EXISTS (SELECT 1 FROM information_schema.columns WHERE table_name = 'agent_logs' AND column_name = 'user_id') THEN
        ALTER TABLE agent_logs ADD COLUMN user_id TEXT;
    END IF;
END $$;

-- Drop foreign key constraint on user_id if it exists (to avoid reference to auth.users)
DO $$
DECLARE
    constraint_name text;
BEGIN
    SELECT conname INTO constraint_name
    FROM pg_constraint
    WHERE conrelid = 'agent_logs'::regclass
      AND contype = 'f'
      AND conkey = (SELECT ARRAY(SELECT attnum FROM pg_attribute WHERE attrelid = 'agent_logs'::regclass AND attname = 'user_id'))
    LIMIT 1;

    IF constraint_name IS NOT NULL THEN
        EXECUTE 'ALTER TABLE agent_logs DROP CONSTRAINT ' || constraint_name;
    END IF;
END $$;

-- Drop policies that depend on user_id column so we can alter its type if needed
DO $$
BEGIN
    EXECUTE 'DROP POLICY IF EXISTS "Users can view their own agent logs" ON agent_logs';
    EXECUTE 'DROP POLICY IF EXISTS "Users can insert their own agent logs" ON agent_logs';
    EXECUTE 'DROP POLICY IF EXISTS "Users can update their own agent logs" ON agent_logs';
    EXECUTE 'DROP POLICY IF EXISTS "Users can delete their own agent logs" ON agent_logs';
END $$;

-- Ensure user_id column is of type TEXT (in case it was UUID from a previous migration)
-- We need to check current type and alter if not TEXT
DO $$
DECLARE
    current_type text;
BEGIN
    SELECT data_type INTO current_type
    FROM information_schema.columns
    WHERE table_name = 'agent_logs' AND column_name = 'user_id';

    IF current_type IS NOT NULL AND current_type != 'text' THEN
        EXECUTE 'ALTER TABLE agent_logs ALTER COLUMN user_id TYPE TEXT USING user_id::TEXT';
    END IF;
END $$;

-- Recreate policies
CREATE POLICY "Users can view their own agent logs" ON agent_logs
  FOR SELECT USING (auth.uid()::text = user_id);

CREATE POLICY "Users can insert their own agent logs" ON agent_logs
  FOR INSERT WITH CHECK (auth.uid()::text = user_id);

CREATE POLICY "Users can update their own agent logs" ON agent_logs
  FOR UPDATE USING (auth.uid()::text = user_id)
  WITH CHECK (auth.uid()::text = user_id);

CREATE POLICY "Users can delete their own agent logs" ON agent_logs
  FOR DELETE USING (auth.uid()::text = user_id);

-- ===== 0003_ai_workspace.sql =====
-- /home/obed/Documents/Eny_consulting/Eny_consulting/supabase/migrations/0003_ai_workspace.sql

insert into permissions (scope) values ('ai:chat')
on conflict (scope) do nothing;

insert into role_permissions (role_id, permission_id)
select r.id, p.id
from roles r
cross join permissions p
where p.scope = 'ai:chat'
on conflict do nothing;

-- ===== 0004_ai_conversations.sql =====
-- /home/obed/Documents/Eny_consulting/Eny_consulting/supabase/migrations/0004_ai_conversations.sql

create table if not exists ai_conversations (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  title text not null default 'ENY AI Desk',
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists ai_messages (
  id uuid primary key default gen_random_uuid(),
  conversation_id uuid not null references ai_conversations(id) on delete cascade,
  role text not null check (role in ('user', 'assistant')),
  content text not null,
  created_at timestamptz not null default now()
);

create index if not exists ai_conversations_user_id_idx on ai_conversations(user_id);
create index if not exists ai_messages_conversation_id_idx on ai_messages(conversation_id, created_at);

alter table ai_conversations enable row level security;
alter table ai_messages enable row level security;

drop policy if exists "Users can manage their AI conversations" on ai_conversations;
create policy "Users can manage their AI conversations" on ai_conversations
for all using (auth.uid() = user_id) with check (auth.uid() = user_id);

drop policy if exists "Users can manage their AI messages" on ai_messages;
create policy "Users can manage their AI messages" on ai_messages
for all using (exists (
  select 1 from ai_conversations c
  where c.id = ai_messages.conversation_id and c.user_id = auth.uid()
)) with check (exists (
  select 1 from ai_conversations c
  where c.id = ai_messages.conversation_id and c.user_id = auth.uid()
));

-- ===== 0005_role_knowledge.sql =====
-- /home/obed/Documents/Eny_consulting/Eny_consulting/supabase/migrations/0005_role_knowledge.sql

create table if not exists knowledge_documents (
  id uuid primary key default gen_random_uuid(),
  title text not null,
  department text not null,
  content text not null,
  source text not null default 'ENY internal knowledge',
  is_active boolean not null default true,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create unique index if not exists knowledge_documents_title_department_idx
  on knowledge_documents(title, department);

create index if not exists knowledge_documents_department_idx
  on knowledge_documents(department) where is_active = true;

alter table knowledge_documents enable row level security;

drop policy if exists "Authenticated users can read active knowledge" on knowledge_documents;
create policy "Authenticated users can read active knowledge"
on knowledge_documents for select
using (auth.role() = 'authenticated' and is_active = true);

insert into knowledge_documents (title, department, content, source)
values
('ENY Executive Operating Principles', 'ceo', 'Prioritize revenue impact, customer outcomes, and clear ownership. Every recommendation should name the decision, responsible owner, timing, expected impact, and measurable success signal. Protect human review for high-consequence customer, financial, and reputation decisions.', 'ENY platform baseline'),
('ENY Enrollment Operating Principles', 'enrollment', 'Treat hot leads as time-sensitive opportunities. Use verified GHL data, respond with relevant context, record next actions, and escalate uncertainty to a human enrollment owner. Do not promise pricing, outcomes, or availability without verified information.', 'ENY platf
orm baseline'),
('ENY Programs and Student Success Principles', 'programs_manager', 'Focus program decisions on delivery quality, student progress, retention, and timely intervention. Distinguish observed engagement data from assumptions and assign a named owner for every intervention.', 'ENY platform baseline'),
('ENY Customer Success Principles', 'customer_success', 'Use empathetic, specific, and timely support. Identify risk early, propose a practical next step, and escalate issues that involve safety, refunds, legal matters, or commitments outside approved policy.', 'ENY platform baseline'),
('ENY Marketing and Business Support Principles', 'business_support', 'Keep communication aligned with ENY expertise in business analysis, AI strategy, and consulting. Draft clearly, preserve the brand voice, and route final publication or sensitive external communication for human approval.', 'ENY platform baseline'),
('ENY Platform Engineering Principles', 'developer', 'Keep permissions in FastAPI, automation logic in n8n, CRM data in GHL, and AI calls in the shared Claude service. Never expose secrets, bypass RBAC, or duplicate GHL leads and contacts in local tables.', 'ENY platform baseline')
on conflict (title, department) do nothing;

-- ===== 0006_cohort_approvals.sql =====
-- /home/obed/Documents/Eny_consulting/Eny_consulting/supabase/migrations/0006_cohort_approvals.sql

create table if not exists cohort_approvals (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete restrict,
  cohort_name text not null,
  source_filter text not null,
  contact_ids jsonb not null,
  batch_size integer not null,
  status text not null default 'approved_for_scoring',
  created_at timestamptz not null default now()
);

create index if not exists cohort_approvals_user_id_idx on cohort_approvals(user_id, created_at desc);

alter table cohort_approvals enable row level security;

drop policy if exists "Users can view their cohort approvals" on cohort_approvals;
create policy "Users can view their cohort approvals" on cohort_approvals
for select using (auth.uid() = user_id);

drop policy if exists "Users can create their cohort approvals" on cohort_approvals;
create policy "Users can create their cohort approvals" on cohort_approvals
for insert with check (auth.uid() = user_id);

-- ===== 0007_batch_execution_results.sql =====
-- /home/obed/Documents/Eny_consulting/Eny_consulting/supabase/migrations/0007_batch_execution_results.sql

create table if not exists batch_execution_results (
  id uuid primary key default gen_random_uuid(),
  approval_id uuid not null references cohort_approvals(id) on delete cascade,
  cohort_name text not null,
  contact_id text not null,
  contact_name text,
  email text,
  phone text,
  source text,
  score integer,
  category text,
  status text not null default 'pending',
  error text,
  retry_count integer not null default 0,
  tags jsonb,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create index if not exists batch_execution_results_approval_idx
  on batch_execution_results(approval_id, created_at desc);
create index if not exists batch_execution_results_queue_idx
  on batch_execution_results(category, status, score desc);
create index if not exists batch_execution_results_contact_idx
  on batch_execution_results(contact_id);

create table if not exists batch_retries (
  id uuid primary key default gen_random_uuid(),
  result_id uuid not null references batch_execution_results(id) on delete cascade,
  attempt_number integer not null default 1,
  error_message text not null,
  status text not null default 'retry_pending',
  created_at timestamptz not null default now()
);

create index if not exists batch_retries_result_idx
  on batch_retries(result_id, created_at desc);

alter table batch_execution_results enable row level security;
alter table batch_retries enable row level security;

drop policy if exists "Users can view their batch execution results" on batch_execution_results;
create policy "Users can view their batch execution results"
on batch_execution_results for select
using (
  exists (
    select 1
    from cohort_approvals ca
    where ca.id = batch_execution_results.approval_id
      and ca.user_id = auth.uid()
  )
);

drop policy if exists "Users can create their batch execution results" on batch_execution_results;
create policy "Users can create their batch execution results"
on batch_execution_results for insert
with check (
  exists (
    select 1
    from cohort_approvals ca
    where ca.id = batch_execution_results.approval_id
      and ca.user_id = auth.uid()
  )
);

drop policy if exists "Users can view their batch retries" on batch_retries;
create policy "Users can view their batch retries"
on batch_retries for select
using (
  exists (
    select 1
    from batch_execution_results ber
    join cohort_approvals ca on ca.id = ber.approval_id
    where ber.id = batch_retries.result_id
      and ca.user_id = auth.uid()
  )
);

drop policy if exists "Users can create their batch retries" on batch_retries;
create policy "Users can create their batch retries"
on batch_retries for insert
with check (
  exists (
    select 1
    from batch_execution_results ber
    join cohort_approvals ca on ca.id = ber.approval_id
    where ber.id = batch_retries.result_id
      and ca.user_id = auth.uid()
  )
);

-- ===== 0008_enrollment_operations.sql =====
-- /home/obed/Documents/Eny_consulting/Eny_consulting/supabase/migrations/0008_enrollment_operations.sql

alter table batch_execution_results
  add column if not exists queue_status text not null default 'new',
  add column if not exists assigned_user_id uuid references auth.users(id) on delete set null,
  add column if not exists follow_up_status text not null default 'not_started',
  add column if not exists follow_up_at timestamptz;

alter table batch_retries
  add column if not exists next_attempt_at timestamptz;

-- Keep the earliest ledger row if 0007 was exercised more than once before
-- idempotency was added. This makes the unique index safe on the live database.
delete from batch_execution_results duplicate
using batch_execution_results keeper
where duplicate.approval_id = keeper.approval_id
  and duplicate.contact_id = keeper.contact_id
  and duplicate.id > keeper.id;

create unique index if not exists batch_execution_results_approval_contact_uidx
  on batch_execution_results(approval_id, contact_id);
create index if not exists batch_execution_results_assignment_idx
  on batch_execution_results(assigned_user_id, queue_status);
create index if not exists batch_retries_due_idx
  on batch_retries(status, next_attempt_at);

create table if not exists enrollment_audit_events (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete restrict,
  result_id uuid references batch_execution_results(id) on delete set null,
  event_type text not null,
  details jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now()
);

create index if not exists enrollment_audit_events_result_idx
  on enrollment_audit_events(result_id, created_at desc);
create index if not exists enrollment_audit_events_type_idx
  on enrollment_audit_events(event_type, created_at desc);

alter table enrollment_audit_events enable row level security;

drop policy if exists "Users can view their enrollment audit events" on enrollment_audit_events;
create policy "Users can view their enrollment audit events"
on enrollment_audit_events for select
using (auth.uid() = user_id);

drop policy if exists "Users can create their enrollment audit events" on enrollment_audit_events;
create policy "Users can create their enrollment audit events"
on enrollment_audit_events for insert
with check (auth.uid() = user_id);

-- Verify the live schema after applying this migration:
-- select table_name, column_name
-- from information_schema.columns
-- where table_name in ('batch_execution_results', 'batch_retries', 'enrollment_audit_events')
-- order by table_name, ordinal_position;

-- ===== 0009_sales_operations_fields.sql =====
-- /home/obed/Documents/Eny_consulting/supabase/migrations/0009_sales_operations_fields.sql

alter table batch_execution_results
  add column if not exists score_origin text not null default 'approved_batch',
  add column if not exists notification_status text not null default 'not_attempted',
  add column if not exists notification_error text,
  add column if not exists notification_sent_at timestamptz,
  add column if not exists last_action_at timestamptz;

create index if not exists batch_execution_results_operations_filter_idx
  on batch_execution_results(queue_status, category, source, score);

-- Backfill the operational clock for existing rows without changing their state.
update batch_execution_results
set last_action_at = coalesce(last_action_at, updated_at, created_at)
where last_action_at is null;

-- ===== 0010_knowledge_vectors.sql =====
-- /home/obed/Documents/Eny_consulting/Eny_consulting/supabase/migrations/0010_knowledge_vectors.sql

create extension if not exists vector with schema extensions;

alter table knowledge_documents
  add column if not exists embedding extensions.vector(1536),
  add column if not exists metadata jsonb not null default '{}'::jsonb;

create index if not exists knowledge_documents_embedding_idx
  on knowledge_documents using ivfflat (embedding extensions.vector_cosine_ops)
  with (lists = 50);

create or replace function match_knowledge_documents(
  query_embedding extensions.vector(1536),
  match_roles text[],
  match_count integer default 5
)
returns table (
  id uuid,
  title text,
  department text,
  content text,
  source text,
  metadata jsonb,
  similarity double precision
)
language sql
stable
as $$
  select
    kd.id,
    kd.title,
    kd.department,
    kd.content,
    kd.source,
    kd.metadata,
    1 - (kd.embedding <=> query_embedding) as similarity
  from knowledge_documents kd
  where kd.is_active = true
    and kd.embedding is not null
    and kd.department = any(match_roles)
  order by kd.embedding <=> query_embedding
  limit match_count;
$$;

-- ===== 0011_knowledge_document_chunks.sql =====
-- /home/obed/Documents/Eny_consulting/supabase/migrations/0011_knowledge_document_chunks.sql

-- A single SOP can contain multiple vector chunks with the same title and department.
-- Keep replacement scoped by title + department in the API instead of enforcing
-- uniqueness on every chunk row.
drop index if exists knowledge_documents_title_department_idx;

create index if not exists knowledge_documents_title_department_idx
  on knowledge_documents(title, department);

-- ===== 0012_batch_operating_policy.sql =====
-- /home/obed/Documents/Eny_consulting/supabase/migrations/0012_batch_operating_policy.sql

alter table cohort_approvals
  add column if not exists decision text not null default 'approved',
  add column if not exists decision_reason text,
  add column if not exists decided_by uuid references auth.users(id) on delete set null,
  add column if not exists decided_at timestamptz;

alter table batch_execution_results
  add column if not exists operating_decision text not null default 'hold',
  add column if not exists failure_class text,
  add column if not exists recovery_owner_id uuid references auth.users(id) on delete set null,
  add column if not exists recovery_status text not null default 'unassigned';

alter table batch_retries
  add column if not exists failure_class text,
  add column if not exists recovery_owner_id uuid references auth.users(id) on delete set null,
  add column if not exists operating_decision text not null default 'hold';

update cohort_approvals
set decision = 'approved',
    decided_at = coalesce(decided_at, created_at)
where status in ('approved_for_scoring', 'executing', 'completed', 'completed_with_failures', 'failed')
  and decision = 'approved';

update batch_execution_results
set operating_decision = 'rerun',
    recovery_status = 'assigned'
where status = 'failed'
  and operating_decision = 'hold';

create index if not exists batch_execution_results_policy_idx
  on batch_execution_results(status, operating_decision, recovery_status, failure_class);
create index if not exists batch_retries_policy_idx
  on batch_retries(status, operating_decision, next_attempt_at);

comment on column cohort_approvals.decision is 'Approval policy decision: approved, rejected, held, or escalated.';
comment on column batch_execution_results.operating_decision is 'Recovery decision: rerun, hold, or escalate.';
comment on column batch_execution_results.failure_class is 'Controlled failure category used to route recovery ownership.';

-- ===== 0013_enrollment_follow_up_lifecycle.sql =====
-- /home/obed/Documents/Eny_consulting/supabase/migrations/0013_enrollment_follow_up_lifecycle.sql

alter table batch_execution_results
  add column if not exists lifecycle_stage text not null default 'not_started',
  add column if not exists next_step text,
  add column if not exists response_at timestamptz,
  add column if not exists booked_at timestamptz,
  add column if not exists enrollment_outcome text,
  add column if not exists lifecycle_updated_at timestamptz;

update batch_execution_results
set lifecycle_stage = case
  when follow_up_status = 'tagged' then 'queued'
  when follow_up_status = 'failed' then 'failed'
  else 'not_started'
end,
    lifecycle_updated_at = coalesce(lifecycle_updated_at, follow_up_at, updated_at, created_at)
where lifecycle_stage = 'not_started';

create index if not exists batch_execution_results_lifecycle_idx
  on batch_execution_results(lifecycle_stage, response_at, booked_at);

comment on column batch_execution_results.lifecycle_stage is 'Enrollment follow-up lifecycle: not_started, queued, outreach_sent, responded, next_step, booked, enrolled, lost, or failed.';
comment on column batch_execution_results.next_step is 'The agreed next action after a lead response.';
comment on column batch_execution_results.enrollment_outcome is 'Final enrollment outcome recorded by the team.';

-- ===== 0014_operational_alerts.sql =====
-- /home/obed/Documents/Eny_consulting/supabase/migrations/0014_operational_alerts.sql

create table if not exists operational_alerts (
  id uuid primary key default gen_random_uuid(),
  team text not null default 'sales_enrollment',
  alert_type text not null,
  severity text not null default 'critical',
  source text not null,
  message text not null,
  result_id uuid references batch_execution_results(id) on delete set null,
  status text not null default 'open',
  details jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now(),
  acknowledged_at timestamptz,
  acknowledged_by uuid references auth.users(id) on delete set null
);

create index if not exists operational_alerts_open_idx
  on operational_alerts(team, status, severity, created_at desc);
create index if not exists operational_alerts_result_idx
  on operational_alerts(result_id, created_at desc);

alter table operational_alerts enable row level security;

drop policy if exists "Sales users can view operational alerts" on operational_alerts;
create policy "Sales users can view operational alerts"
on operational_alerts for select
using (
  exists (
    select 1 from user_roles ur
    join roles r on r.id = ur.role_id
    where ur.user_id = auth.uid()
      and r.name in ('ceo', 'enrollment')
  )
);

drop policy if exists "Sales users can create operational alerts" on operational_alerts;
create policy "Sales users can create operational alerts"
on operational_alerts for insert
with check (auth.uid() is not null);

drop policy if exists "Sales users can acknowledge operational alerts" on operational_alerts;
create policy "Sales users can acknowledge operational alerts"
on operational_alerts for update
using (auth.uid() is not null)
with check (auth.uid() is not null);

-- ===== 0015_executive_assistant_permissions.sql =====
-- /home/obed/Documents/Eny_consulting/supabase/migrations/0015_executive_assistant_permissions.sql

insert into permissions (scope) values
  ('assistant:briefing:read'),
  ('assistant:briefing:write')
on conflict (scope) do nothing;

insert into role_permissions (role_id, permission_id)
select r.id, p.id
from roles r
cross join permissions p
where r.name in ('ceo', 'executive_assistant')
  and p.scope in ('assistant:briefing:read', 'assistant:briefing:write')
on conflict do nothing;

comment on table permissions is 'EA briefing scopes are intentionally separate from generic AI chat and workflow trigger permissions.';

-- ===== 0016_ea_coordination_research.sql =====
-- /home/obed/Documents/Eny_consulting/supabase/migrations/0016_ea_coordination_research.sql

insert into permissions (scope) values
  ('assistant:automation:trigger'),
  ('assistant:research:write')
on conflict (scope) do nothing;

insert into role_permissions (role_id, permission_id)
select r.id, p.id
from roles r
cross join permissions p
where r.name in ('ceo', 'executive_assistant')
  and p.scope in ('assistant:automation:trigger', 'assistant:research:write')
on conflict do nothing;

create table if not exists ea_research_briefs (
  id uuid primary key default gen_random_uuid(),
  title text not null,
  source_url text not null,
  summary text not null,
  confidence text not null default 'unverified',
  status text not null default 'draft',
  requires_approval boolean not null default true,
  created_by uuid not null references auth.users(id) on delete restrict,
  reviewed_by uuid references auth.users(id) on delete set null,
  review_note text,
  created_at timestamptz not null default now(),
  reviewed_at timestamptz
);

create index if not exists ea_research_briefs_status_idx
  on ea_research_briefs(status, created_at desc);

alter table ea_research_briefs enable row level security;

drop policy if exists "EA users can view research briefs" on ea_research_briefs;
create policy "EA users can view research briefs"
on ea_research_briefs for select
using (auth.uid() is not null);

drop policy if exists "EA users can create research briefs" on ea_research_briefs;
create policy "EA users can create research briefs"
on ea_research_briefs for insert
with check (auth.uid() = created_by);

drop policy if exists "EA users can review research briefs" on ea_research_briefs;
create policy "EA users can review research briefs"
on ea_research_briefs for update
using (auth.uid() is not null)
with check (auth.uid() is not null);

-- ===== 0017_ea_action_reporting.sql =====
-- /home/obed/Documents/Eny_consulting/supabase/migrations/0017_ea_action_reporting.sql

create table if not exists ea_action_items (
  id uuid primary key default gen_random_uuid(),
  title text not null,
  action_type text not null,
  status text not null default 'open',
  priority text not null default 'normal',
  due_at timestamptz,
  completed_at timestamptz,
  owner_id uuid references auth.users(id) on delete set null,
  source text not null default 'ea_workspace',
  details jsonb not null default '{}'::jsonb,
  created_by uuid not null references auth.users(id) on delete restrict,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists ea_action_events (
  id uuid primary key default gen_random_uuid(),
  action_id uuid not null references ea_action_items(id) on delete cascade,
  actor_id uuid not null references auth.users(id) on delete restrict,
  event_type text not null,
  details jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now()
);

create index if not exists ea_action_items_status_idx on ea_action_items(status, due_at);
create index if not exists ea_action_items_type_idx on ea_action_items(action_type, status);
create index if not exists ea_action_events_action_idx on ea_action_events(action_id, created_at desc);

alter table ea_action_items enable row level security;
alter table ea_action_events enable row level security;

drop policy if exists "EA users can view action items" on ea_action_items;
create policy "EA users can view action items" on ea_action_items for select using (auth.uid() is not null);
drop policy if exists "EA users can create action items" on ea_action_items;
create policy "EA users can create action items" on ea_action_items for insert with check (auth.uid() = created_by);
drop policy if exists "EA users can update action items" on ea_action_items;
create policy "EA users can update action items" on ea_action_items for update using (auth.uid() is not null) with check (auth.uid() is not null);
drop policy if exists "EA users can view action events" on ea_action_events;
create policy "EA users can view action events" on ea_action_events for select using (auth.uid() is not null);
drop policy if exists "EA users can create action events" on ea_action_events;
create policy "EA users can create action events" on ea_action_events for insert with check (auth.uid() = actor_id);

-- ===== 0018_marketing_rbac.sql =====
-- /home/obed/Documents/Eny_consulting/Eny_consulting/supabase/migrations/0018_marketing_rbac.sql

insert into roles (name) values
  ('marketing'),
  ('marketing_lead')
on conflict (name) do nothing;

insert into permissions (scope) values
  ('marketing:read'),
  ('marketing:write'),
  ('marketing:approve'),
  ('marketing:publish'),
  ('marketing:analytics'),
  ('marketing:configure'),
  ('marketing:research')
on conflict (scope) do nothing;

-- Marketing staff can create, edit, analyze, and submit work.
insert into role_permissions (role_id, permission_id)
select r.id, p.id
from roles r
cross join permissions p
where r.name = 'marketing'
  and p.scope in (
    'marketing:read',
    'marketing:write',
    'marketing:analytics',
    'marketing:research'
  )
on conflict do nothing;

-- Marketing leads can approve, publish, configure, and research.
insert into role_permissions (role_id, permission_id)
select r.id, p.id
from roles r
cross join permissions p
where r.name = 'marketing_lead'
  and p.scope like 'marketing:%'
on conflict do nothing;

-- CEO receives complete Marketing visibility and control.
insert into role_permissions (role_id, permission_id)
select r.id, p.id
from roles r
cross join permissions p
where r.name = 'ceo'
  and p.scope like 'marketing:%'
on conflict do nothing;

-- ===== 0019_marketing_content_workspace.sql =====
-- /home/obed/Documents/Eny_consulting/Eny_consulting/supabase/migrations/0019_marketing_content_workspace.sql

create table if not exists marketing_content_items (
  id uuid primary key default gen_random_uuid(),
  title text not null,
  content_type text not null,
  channel text not null,
  status text not null default 'draft',
  content text not null,
  campaign_owner_id uuid references auth.users(id) on delete set null,
  due_at timestamptz,
  prompt text,
  source_documents jsonb not null default '[]'::jsonb,
  confidence text not null default 'unverified',
  revision integer not null default 1,
  approval_required boolean not null default true,
  created_by uuid not null references auth.users(id) on delete restrict,
  approved_by uuid references auth.users(id) on delete set null,
  approved_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists marketing_content_events (
  id uuid primary key default gen_random_uuid(),
  content_id uuid not null references marketing_content_items(id) on delete cascade,
  actor_id uuid not null references auth.users(id) on delete restrict,
  event_type text not null,
  details jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now()
);

create index if not exists marketing_content_status_idx on marketing_content_items(status, due_at);
create index if not exists marketing_content_channel_idx on marketing_content_items(channel, content_type);
create index if not exists marketing_content_events_idx on marketing_content_events(content_id, created_at desc);

alter table marketing_content_items enable row level security;
alter table marketing_content_events enable row level security;

drop policy if exists "Marketing users can view content" on marketing_content_items;
create policy "Marketing users can view content" on marketing_content_items for select using (auth.uid() is not null);
drop policy if exists "Marketing users can create content" on marketing_content_items;
create policy "Marketing users can create content" on marketing_content_items for insert with check (auth.uid() = created_by);
drop policy if exists "Marketing users can update content" on marketing_content_items;
create policy "Marketing users can update content" on marketing_content_items for update using (auth.uid() is not null) with check (auth.uid() is not null);
drop policy if exists "Marketing users can view events" on marketing_content_events;
create policy "Marketing users can view events" on marketing_content_events for select using (auth.uid() is not null);
drop policy if exists "Marketing users can create events" on marketing_content_events;
create policy "Marketing users can create events" on marketing_content_events for insert with check (auth.uid() = actor_id);

-- ===== 0020_marketing_deliveries.sql =====
-- /home/obed/Documents/Eny_consulting/Eny_consulting/supabase/migrations/0020_marketing_deliveries.sql

insert into permissions (scope) values
  ('marketing:send'),
  ('marketing:integrations'),
  ('marketing:approve_sensitive')
on conflict (scope) do nothing;

insert into role_permissions (role_id, permission_id)
select r.id, p.id
from roles r
cross join permissions p
where r.name in ('ceo', 'marketing_lead')
  and p.scope in ('marketing:send', 'marketing:integrations')
on conflict do nothing;

insert into role_permissions (role_id, permission_id)
select r.id, p.id
from roles r
cross join permissions p
where r.name = 'ceo'
  and p.scope = 'marketing:approve_sensitive'
on conflict do nothing;

create table if not exists marketing_deliveries (
  id uuid primary key default gen_random_uuid(),
  content_id uuid not null references marketing_content_items(id) on delete cascade,
  channel text not null,
  provider text not null,
  status text not null default 'scheduled',
  scheduled_at timestamptz not null,
  sent_at timestamptz,
  external_id text,
  recipient_count integer not null default 0,
  metrics jsonb not null default '{}'::jsonb,
  details jsonb not null default '{}'::jsonb,
  error text,
  created_by uuid not null references auth.users(id) on delete restrict,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists marketing_delivery_events (
  id uuid primary key default gen_random_uuid(),
  delivery_id uuid not null references marketing_deliveries(id) on delete cascade,
  actor_id uuid not null references auth.users(id) on delete restrict,
  event_type text not null,
  details jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now()
);

create index if not exists marketing_deliveries_status_idx on marketing_deliveries(status, scheduled_at);
create index if not exists marketing_deliveries_content_idx on marketing_deliveries(content_id, created_at desc);
create index if not exists marketing_delivery_events_idx on marketing_delivery_events(delivery_id, created_at desc);

alter table marketing_deliveries enable row level security;
alter table marketing_delivery_events enable row level security;

drop policy if exists "Marketing users can view deliveries" on marketing_deliveries;
create policy "Marketing users can view deliveries" on marketing_deliveries for select using (auth.uid() is not null);
drop policy if exists "Marketing senders can create deliveries" on marketing_deliveries;
create policy "Marketing senders can create deliveries" on marketing_deliveries for insert with check (auth.uid() = created_by);
drop policy if exists "Marketing users can update deliveries" on marketing_deliveries;
create policy "Marketing users can update deliveries" on marketing_deliveries for update using (auth.uid() is not null) with check (auth.uid() is not null);
drop policy if exists "Marketing users can view delivery events" on marketing_delivery_events;
create policy "Marketing users can view delivery events" on marketing_delivery_events for select using (auth.uid() is not null);
drop policy if exists "Marketing users can create delivery events" on marketing_delivery_events;
create policy "Marketing users can create delivery events" on marketing_delivery_events for insert with check (auth.uid() = actor_id);

-- ===== 0021_marketing_intelligence.sql =====
-- /home/obed/Documents/Eny_consulting/Eny_consulting/supabase/migrations/0021_marketing_intelligence.sql

insert into permissions (scope) values
  ('marketing:seo'),
  ('marketing:social')
on conflict (scope) do nothing;

insert into role_permissions (role_id, permission_id)
select r.id, p.id
from roles r
cross join permissions p
where r.name in ('ceo', 'marketing', 'marketing_lead')
  and p.scope in ('marketing:seo', 'marketing:social')
on conflict do nothing;

create table if not exists marketing_seo_observations (
  id uuid primary key default gen_random_uuid(),
  observation_type text not null,
  keyword text,
  url text,
  value jsonb not null default '{}'::jsonb,
  source text not null,
  observed_at timestamptz not null,
  created_by uuid not null references auth.users(id) on delete restrict,
  created_at timestamptz not null default now()
);

create table if not exists marketing_social_mentions (
  id uuid primary key default gen_random_uuid(),
  platform text not null,
  external_id text,
  author text,
  text text not null,
  url text,
  matched_term text not null,
  classification text not null default 'unclassified',
  sentiment text not null default 'unclassified',
  risk_level text not null default 'low',
  status text not null default 'open',
  source text not null,
  observed_at timestamptz not null,
  owner_id uuid references auth.users(id) on delete set null,
  metadata_json jsonb not null default '{}'::jsonb,
  created_by uuid not null references auth.users(id) on delete restrict,
  created_at timestamptz not null default now()
);

create table if not exists marketing_intelligence_events (
  id uuid primary key default gen_random_uuid(),
  entity_type text not null,
  entity_id uuid not null,
  actor_id uuid not null references auth.users(id) on delete restrict,
  event_type text not null,
  details jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now()
);

create index if not exists marketing_seo_observations_type_idx on marketing_seo_observations(observation_type, observed_at desc);
create index if not exists marketing_seo_observations_keyword_idx on marketing_seo_observations(keyword, observed_at desc);
create index if not exists marketing_social_mentions_risk_idx on marketing_social_mentions(risk_level, status, observed_at desc);
create index if not exists marketing_social_mentions_platform_idx on marketing_social_mentions(platform, observed_at desc);
create index if not exists marketing_intelligence_events_entity_idx on marketing_intelligence_events(entity_type, entity_id, created_at desc);

alter table marketing_seo_observations enable row level security;
alter table marketing_social_mentions enable row level security;
alter table marketing_intelligence_events enable row level security;

create policy "Authenticated users can view Marketing SEO observations" on marketing_seo_observations for select using (auth.uid() is not null);
create policy "Authenticated users can view Marketing social mentions" on marketing_social_mentions for select using (auth.uid() is not null);
create policy "Authenticated users can view Marketing intelligence events" on marketing_intelligence_events for select using (auth.uid() is not null);

-- ===== 0022_marketing_video_analytics.sql =====
-- /home/obed/Documents/Eny_consulting/Eny_consulting/supabase/migrations/0022_marketing_video_analytics.sql

create table if not exists marketing_video_assets (
  id uuid primary key default gen_random_uuid(),
  title text not null,
  original_filename text not null,
  mime_type text not null,
  size_bytes bigint not null,
  storage_path text not null unique,
  status text not null default 'uploaded',
  transcript text,
  duration_seconds integer,
  transcript_segments jsonb not null default '[]'::jsonb,
  transcript_provider text,
  generated_outputs jsonb not null default '[]'::jsonb,
  created_by uuid not null references auth.users(id) on delete restrict,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists marketing_metric_observations (
  id uuid primary key default gen_random_uuid(),
  metric_key text not null,
  metric_value numeric not null,
  campaign_name text,
  channel text,
  provider text not null,
  source text not null,
  observed_at timestamptz not null,
  metadata_json jsonb not null default '{}'::jsonb,
  created_by uuid not null references auth.users(id) on delete restrict,
  created_at timestamptz not null default now()
);

create index if not exists marketing_video_assets_status_idx on marketing_video_assets(status, created_at desc);
create index if not exists marketing_metric_observations_metric_idx on marketing_metric_observations(metric_key, observed_at desc);
create index if not exists marketing_metric_observations_campaign_idx on marketing_metric_observations(campaign_name, observed_at desc);

alter table marketing_video_assets enable row level security;
alter table marketing_metric_observations enable row level security;

create policy "Authenticated users can view Marketing video assets" on marketing_video_assets for select using (auth.uid() is not null);
create policy "Authenticated users can view Marketing metric observations" on marketing_metric_observations for select using (auth.uid() is not null);

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values (
  'marketing-video',
  'marketing-video',
  false,
  262144000,
  array['video/mp4', 'video/webm', 'video/quicktime', 'audio/mpeg', 'audio/mp4', 'audio/wav', 'audio/webm']
)
on conflict (id) do update set
  public = false,
  file_size_limit = excluded.file_size_limit,
  allowed_mime_types = excluded.allowed_mime_types;

-- ===== 0023_marketing_governance_reporting.sql =====
-- /home/obed/Documents/Eny_consulting/Eny_consulting/supabase/migrations/0023_marketing_governance_reporting.sql

alter table marketing_content_items
  add column if not exists requires_ceo_approval boolean not null default false,
  add column if not exists compliance_flags jsonb not null default '[]'::jsonb;

alter table marketing_video_assets
  add column if not exists duration_seconds integer;

do $$
begin
  if exists (
    select 1 from information_schema.columns
    where table_schema = 'public' and table_name = 'marketing_metric_observations' and column_name = 'metadata'
  ) and not exists (
    select 1 from information_schema.columns
    where table_schema = 'public' and table_name = 'marketing_metric_observations' and column_name = 'metadata_json'
  ) then
    alter table marketing_metric_observations rename column metadata to metadata_json;
  else
    alter table marketing_metric_observations add column if not exists metadata_json jsonb not null default '{}'::jsonb;
  end if;
end $$;

create table if not exists marketing_content_versions (
  id uuid primary key default gen_random_uuid(),
  content_id uuid not null references marketing_content_items(id) on delete cascade,
  revision integer not null,
  snapshot jsonb not null,
  change_note text not null,
  changed_by uuid not null references auth.users(id) on delete restrict,
  created_at timestamptz not null default now(),
  unique (content_id, revision)
);

create table if not exists marketing_weekly_reviews (
  id uuid primary key default gen_random_uuid(),
  week_start date not null,
  summary text not null,
  decisions jsonb not null default '[]'::jsonb,
  metrics_snapshot jsonb not null default '{}'::jsonb,
  attendees jsonb not null default '[]'::jsonb,
  completed_by uuid not null references auth.users(id) on delete restrict,
  created_at timestamptz not null default now(),
  unique (week_start)
);

create index if not exists marketing_content_versions_history_idx on marketing_content_versions(content_id, revision desc);
create index if not exists marketing_weekly_reviews_week_idx on marketing_weekly_reviews(week_start desc);

alter table marketing_content_versions enable row level security;
alter table marketing_weekly_reviews enable row level security;

create policy "Authenticated users can view Marketing content versions" on marketing_content_versions for select using (auth.uid() is not null);
create policy "Authenticated users can create Marketing content versions" on marketing_content_versions for insert with check (auth.uid() = changed_by);
create policy "Authenticated users can view Marketing weekly reviews" on marketing_weekly_reviews for select using (auth.uid() is not null);
create policy "Authenticated users can create Marketing weekly reviews" on marketing_weekly_reviews for insert with check (auth.uid() = completed_by);

-- ===== 0024_graphic_designer_foundation.sql =====
-- /home/obed/Documents/Eny_consulting/Eny_consulting/supabase/migrations/0024_graphic_designer_foundation.sql

insert into roles (name) values ('graphic_designer')
on conflict (name) do nothing;

insert into permissions (scope) values
  ('design:workspace'),
  ('design:manage'),
  ('design:write'),
  ('design:read_marketing'),
  ('design:read_programs'),
  ('design:review_marketing'),
  ('design:review_programs'),
  ('design:templates'),
  ('design:funnels'),
  ('design:analytics'),
  ('design:publish')
on conflict (scope) do nothing;

-- Designer owns creation and design operations, but not final approval.
insert into role_permissions (role_id, permission_id)
select r.id, p.id
from roles r
cross join permissions p
where r.name = 'graphic_designer'
  and p.scope in ('design:workspace', 'design:manage', 'design:write', 'design:templates', 'design:funnels', 'design:analytics')
on conflict do nothing;

-- Marketing roles can read approved Marketing assets. Leads can review and publish them.
insert into role_permissions (role_id, permission_id)
select r.id, p.id
from roles r
cross join permissions p
where r.name in ('marketing', 'business_support')
  and p.scope in ('design:workspace', 'design:read_marketing')
on conflict do nothing;

insert into role_permissions (role_id, permission_id)
select r.id, p.id
from roles r
cross join permissions p
where r.name = 'marketing_lead'
  and p.scope in ('design:workspace', 'design:read_marketing', 'design:review_marketing', 'design:templates', 'design:funnels', 'design:analytics', 'design:publish')
on conflict do nothing;

-- Programs can review program materials. Student Success can read approved assets only.
insert into role_permissions (role_id, permission_id)
select r.id, p.id
from roles r
cross join permissions p
where r.name = 'programs_manager'
  and p.scope in ('design:workspace', 'design:read_programs', 'design:review_programs')
on conflict do nothing;

insert into role_permissions (role_id, permission_id)
select r.id, p.id
from roles r
cross join permissions p
where r.name = 'customer_success'
  and p.scope in ('design:workspace', 'design:read_programs')
on conflict do nothing;

-- CEO has full visibility and control across all Designer resources.
insert into role_permissions (role_id, permission_id)
select r.id, p.id
from roles r
cross join permissions p
where r.name = 'ceo'
  and p.scope like 'design:%'
on conflict do nothing;

create table if not exists design_system_documents (
  id uuid primary key default gen_random_uuid(),
  document_key text not null,
  title text not null,
  category text not null,
  audience text not null check (audience in ('shared', 'marketing', 'programs', 'student_success')),
  status text not null default 'draft' check (status in ('draft', 'in_review', 'approved', 'archived')),
  source_status text not null default 'unverified' check (source_status in ('unverified', 'verified')),
  source_reference text,
  content text not null,
  metadata_json jsonb not null default '{}'::jsonb,
  version integer not null default 1,
  created_by uuid not null references auth.users(id) on delete restrict,
  updated_by uuid not null references auth.users(id) on delete restrict,
  approved_by uuid references auth.users(id) on delete set null,
  approved_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (document_key, audience)
);

create table if not exists design_system_document_versions (
  id uuid primary key default gen_random_uuid(),
  document_id uuid not null references design_system_documents(id) on delete cascade,
  version integer not null,
  snapshot jsonb not null,
  change_note text not null,
  changed_by uuid not null references auth.users(id) on delete restrict,
  created_at timestamptz not null default now(),
  unique (document_id, version)
);

create table if not exists design_system_document_events (
  id uuid primary key default gen_random_uuid(),
  document_id uuid not null references design_system_documents(id) on delete cascade,
  actor_id uuid not null references auth.users(id) on delete restrict,
  event_type text not null,
  details jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now()
);

create index if not exists design_documents_audience_status_idx on design_system_documents(audience, status, category);
create index if not exists design_document_versions_idx on design_system_document_versions(document_id, version desc);
create index if not exists design_document_events_idx on design_system_document_events(document_id, created_at desc);

alter table design_system_documents enable row level security;
alter table design_system_document_versions enable row level security;
alter table design_system_document_events enable row level security;

drop policy if exists "Designer and audience roles can read design documents" on design_system_documents;
create policy "Designer and audience roles can read design documents" on design_system_documents for select using (
  exists (
    select 1 from user_roles ur
    join role_permissions rp on rp.role_id = ur.role_id
    join permissions p on p.id = rp.permission_id
    where ur.user_id = auth.uid() and p.scope = 'design:manage'
  )
  or (
    status = 'approved' and audience in ('marketing', 'shared') and exists (
      select 1 from user_roles ur
      join role_permissions rp on rp.role_id = ur.role_id
      join permissions p on p.id = rp.permission_id
      where ur.user_id = auth.uid() and p.scope = 'design:read_marketing'
    )
  )
  or (
    status = 'approved' and audience in ('programs', 'student_success', 'shared') and exists (
      select 1 from user_roles ur
      join role_permissions rp on rp.role_id = ur.role_id
      join permissions p on p.id = rp.permission_id
      where ur.user_id = auth.uid() and p.scope = 'design:read_programs'
    )
  )
  or (
    audience in ('marketing', 'shared') and status = 'in_review' and exists (
      select 1 from user_roles ur
      join role_permissions rp on rp.role_id = ur.role_id
      join permissions p on p.id = rp.permission_id
      where ur.user_id = auth.uid() and p.scope = 'design:review_marketing'
    )
  )
  or (
    audience in ('programs', 'student_success', 'shared') and status = 'in_review' and exists (
      select 1 from user_roles ur
      join role_permissions rp on rp.role_id = ur.role_id
      join permissions p on p.id = rp.permission_id
      where ur.user_id = auth.uid() and p.scope = 'design:review_programs'
    )
  )
);

drop policy if exists "Audience roles can read design document versions" on design_system_document_versions;
create policy "Audience roles can read design document versions" on design_system_document_versions for select using (
  exists (
    select 1 from design_system_documents d
    where d.id = document_id and (
      exists (
        select 1 from user_roles ur
        join role_permissions rp on rp.role_id = ur.role_id
        join permissions p on p.id = rp.permission_id
        where ur.user_id = auth.uid() and p.scope = 'design:manage'
      )
      or (d.status = 'approved' and d.audience in ('marketing', 'shared') and exists (
        select 1 from user_roles ur join role_permissions rp on rp.role_id = ur.role_id join permissions p on p.id = rp.permission_id
        where ur.user_id = auth.uid() and p.scope = 'design:read_marketing'
      ))
      or (d.status = 'approved' and d.audience in ('programs', 'student_success', 'shared') and exists (
        select 1 from user_roles ur join role_permissions rp on rp.role_id = ur.role_id join permissions p on p.id = rp.permission_id
        where ur.user_id = auth.uid() and p.scope = 'design:read_programs'
      ))
      or (d.status = 'in_review' and d.audience in ('marketing', 'shared') and exists (
        select 1 from user_roles ur join role_permissions rp on rp.role_id = ur.role_id join permissions p on p.id = rp.permission_id
        where ur.user_id = auth.uid() and p.scope = 'design:review_marketing'
      ))
      or (d.status = 'in_review' and d.audience in ('programs', 'student_success', 'shared') and exists (
        select 1 from user_roles ur join role_permissions rp on rp.role_id = ur.role_id join permissions p on p.id = rp.permission_id
        where ur.user_id = auth.uid() and p.scope = 'design:review_programs'
      ))
    )
  )
);

drop policy if exists "Audience roles can read design document events" on design_system_document_events;
create policy "Audience roles can read design document events" on design_system_document_events for select using (
  exists (
    select 1 from design_system_documents d
    where d.id = document_id and (
      exists (
        select 1 from user_roles ur
        join role_permissions rp on rp.role_id = ur.role_id
        join permissions p on p.id = rp.permission_id
        where ur.user_id = auth.uid() and p.scope = 'design:manage'
      )
      or (d.status = 'approved' and d.audience in ('marketing', 'shared') and exists (
        select 1 from user_roles ur join role_permissions rp on rp.role_id = ur.role_id join permissions p on p.id = rp.permission_id
        where ur.user_id = auth.uid() and p.scope = 'design:read_marketing'
      ))
      or (d.status = 'approved' and d.audience in ('programs', 'student_success', 'shared') and exists (
        select 1 from user_roles ur join role_permissions rp on rp.role_id = ur.role_id join permissions p on p.id = rp.permission_id
        where ur.user_id = auth.uid() and p.scope = 'design:read_programs'
      ))
      or (d.status = 'in_review' and d.audience in ('marketing', 'shared') and exists (
        select 1 from user_roles ur join role_permissions rp on rp.role_id = ur.role_id join permissions p on p.id = rp.permission_id
        where ur.user_id = auth.uid() and p.scope = 'design:review_marketing'
      ))
      or (d.status = 'in_review' and d.audience in ('programs', 'student_success', 'shared') and exists (
        select 1 from user_roles ur join role_permissions rp on rp.role_id = ur.role_id join permissions p on p.id = rp.permission_id
        where ur.user_id = auth.uid() and p.scope = 'design:review_programs'
      ))
    )
  )
);

-- ===== 0025_design_requests_assets_templates.sql =====
-- /home/obed/Documents/Eny_consulting/Eny_consulting/supabase/migrations/0025_design_requests_assets_templates.sql

insert into permissions (scope) values
  ('design:request'),
  ('design:publish_marketing'),
  ('design:publish_programs')
on conflict (scope) do nothing;

insert into role_permissions (role_id, permission_id)
select r.id, p.id
from roles r
cross join permissions p
where r.name in ('marketing', 'business_support', 'programs_manager', 'customer_success')
  and p.scope = 'design:request'
on conflict do nothing;

insert into role_permissions (role_id, permission_id)
select r.id, p.id
from roles r
cross join permissions p
where r.name in ('graphic_designer', 'marketing_lead')
  and p.scope = 'design:request'
on conflict do nothing;

insert into role_permissions (role_id, permission_id)
select r.id, p.id
from roles r
cross join permissions p
where r.name = 'marketing_lead'
  and p.scope = 'design:publish_marketing'
on conflict do nothing;

insert into role_permissions (role_id, permission_id)
select r.id, p.id
from roles r
cross join permissions p
where r.name = 'programs_manager'
  and p.scope = 'design:publish_programs'
on conflict do nothing;

insert into role_permissions (role_id, permission_id)
select r.id, p.id
from roles r
cross join permissions p
where r.name = 'ceo'
  and p.scope like 'design:%'
on conflict do nothing;

create table if not exists design_requests (
  id uuid primary key default gen_random_uuid(),
  title text not null,
  brief text not null,
  request_type text not null,
  audience text not null check (audience in ('shared', 'marketing', 'programs', 'student_success')),
  status text not null default 'requested' check (status in ('requested', 'in_progress', 'in_review', 'completed', 'cancelled')),
  requester_id uuid not null references auth.users(id) on delete restrict,
  owner_id uuid references auth.users(id) on delete set null,
  due_at timestamptz,
  campaign_name text,
  program_name text,
  source_content_id uuid references marketing_content_items(id) on delete set null,
  source_video_asset_id uuid references marketing_video_assets(id) on delete set null,
  reference_urls jsonb not null default '[]'::jsonb,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists design_request_events (
  id uuid primary key default gen_random_uuid(),
  request_id uuid not null references design_requests(id) on delete cascade,
  actor_id uuid not null references auth.users(id) on delete restrict,
  event_type text not null,
  details jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now()
);

create table if not exists design_templates (
  id uuid primary key default gen_random_uuid(),
  template_key text not null,
  title text not null,
  category text not null,
  audience text not null check (audience in ('shared', 'marketing', 'programs', 'student_success')),
  provider text not null default 'manual_canva',
  provider_template_id text,
  template_url text,
  status text not null default 'draft' check (status in ('draft', 'in_review', 'approved', 'archived')),
  base_brand_document_id uuid not null references design_system_documents(id) on delete restrict,
  base_brand_version integer not null,
  locked_fields jsonb not null default '[]'::jsonb,
  locked_values jsonb not null default '{}'::jsonb,
  editable_fields jsonb not null default '[]'::jsonb,
  usage_rights jsonb not null default '{}'::jsonb,
  version integer not null default 1,
  created_by uuid not null references auth.users(id) on delete restrict,
  updated_by uuid not null references auth.users(id) on delete restrict,
  approved_by uuid references auth.users(id) on delete set null,
  approved_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (template_key, audience)
);

create table if not exists design_template_versions (
  id uuid primary key default gen_random_uuid(),
  template_id uuid not null references design_templates(id) on delete cascade,
  version integer not null,
  snapshot jsonb not null,
  change_note text not null,
  changed_by uuid not null references auth.users(id) on delete restrict,
  created_at timestamptz not null default now(),
  unique (template_id, version)
);

create table if not exists design_template_events (
  id uuid primary key default gen_random_uuid(),
  template_id uuid not null references design_templates(id) on delete cascade,
  actor_id uuid not null references auth.users(id) on delete restrict,
  event_type text not null,
  details jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now()
);

create table if not exists design_assets (
  id uuid primary key default gen_random_uuid(),
  title text not null,
  asset_type text not null,
  audience text not null check (audience in ('shared', 'marketing', 'programs', 'student_success')),
  status text not null default 'draft' check (status in ('draft', 'in_review', 'approved', 'published', 'rejected', 'archived')),
  provider text not null default 'manual_upload',
  request_id uuid references design_requests(id) on delete set null,
  template_id uuid references design_templates(id) on delete set null,
  template_version integer,
  locked_values_snapshot jsonb not null default '{}'::jsonb,
  variant_values jsonb not null default '{}'::jsonb,
  brand_document_id uuid not null references design_system_documents(id) on delete restrict,
  brand_version integer not null,
  campaign_name text,
  program_name text,
  source_content_id uuid references marketing_content_items(id) on delete set null,
  source_video_asset_id uuid references marketing_video_assets(id) on delete set null,
  usage_rights jsonb not null default '{}'::jsonb,
  revision integer not null default 1,
  created_by uuid not null references auth.users(id) on delete restrict,
  updated_by uuid not null references auth.users(id) on delete restrict,
  approved_by uuid references auth.users(id) on delete set null,
  approved_at timestamptz,
  published_by uuid references auth.users(id) on delete set null,
  published_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists design_asset_files (
  id uuid primary key default gen_random_uuid(),
  asset_id uuid not null references design_assets(id) on delete cascade,
  file_kind text not null check (file_kind in ('source', 'export', 'preview')),
  provider text not null default 'manual_upload',
  original_filename text not null,
  mime_type text not null,
  size_bytes bigint not null,
  storage_path text not null unique,
  created_by uuid not null references auth.users(id) on delete restrict,
  created_at timestamptz not null default now()
);

create table if not exists design_asset_versions (
  id uuid primary key default gen_random_uuid(),
  asset_id uuid not null references design_assets(id) on delete cascade,
  revision integer not null,
  snapshot jsonb not null,
  change_note text not null,
  changed_by uuid not null references auth.users(id) on delete restrict,
  created_at timestamptz not null default now(),
  unique (asset_id, revision)
);

create table if not exists design_asset_events (
  id uuid primary key default gen_random_uuid(),
  asset_id uuid not null references design_assets(id) on delete cascade,
  actor_id uuid not null references auth.users(id) on delete restrict,
  event_type text not null,
  details jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now()
);

create index if not exists design_requests_queue_idx on design_requests(status, audience, due_at);
create index if not exists design_request_events_history_idx on design_request_events(request_id, created_at desc);
create index if not exists design_templates_audience_status_idx on design_templates(audience, status, category);
create index if not exists design_template_versions_history_idx on design_template_versions(template_id, version desc);
create index if not exists design_assets_queue_idx on design_assets(audience, status, created_at desc);
create index if not exists design_asset_files_asset_idx on design_asset_files(asset_id, created_at desc);
create index if not exists design_asset_versions_history_idx on design_asset_versions(asset_id, revision desc);
create index if not exists design_asset_events_history_idx on design_asset_events(asset_id, created_at desc);

alter table design_requests enable row level security;
alter table design_request_events enable row level security;
alter table design_templates enable row level security;
alter table design_template_versions enable row level security;
alter table design_template_events enable row level security;
alter table design_assets enable row level security;
alter table design_asset_files enable row level security;
alter table design_asset_versions enable row level security;
alter table design_asset_events enable row level security;

create policy "Requester or Designer can read design requests" on design_requests for select using (
  requester_id = auth.uid() or exists (
    select 1 from user_roles ur join role_permissions rp on rp.role_id = ur.role_id join permissions p on p.id = rp.permission_id
    where ur.user_id = auth.uid() and p.scope = 'design:manage'
  )
);
create policy "Request participants can read request events" on design_request_events for select using (
  exists (select 1 from design_requests r where r.id = request_id)
);

create policy "Audience roles can read design templates" on design_templates for select using (
  exists (select 1 from user_roles ur join role_permissions rp on rp.role_id = ur.role_id join permissions p on p.id = rp.permission_id where ur.user_id = auth.uid() and p.scope = 'design:manage')
  or (status = 'approved' and audience in ('marketing', 'shared') and exists (select 1 from user_roles ur join role_permissions rp on rp.role_id = ur.role_id join permissions p on p.id = rp.permission_id where ur.user_id = auth.uid() and p.scope = 'design:templates'))
  or (status = 'approved' and audience in ('programs', 'student_success', 'shared') and exists (select 1 from user_roles ur join role_permissions rp on rp.role_id = ur.role_id join permissions p on p.id = rp.permission_id where ur.user_id = auth.uid() and p.scope = 'design:read_programs'))
  or (status = 'in_review' and audience = 'marketing' and exists (select 1 from user_roles ur join role_permissions rp on rp.role_id = ur.role_id join permissions p on p.id = rp.permission_id where ur.user_id = auth.uid() and p.scope = 'design:review_marketing'))
  or (status = 'in_review' and audience in ('programs', 'student_success') and exists (select 1 from user_roles ur join role_permissions rp on rp.role_id = ur.role_id join permissions p on p.id = rp.permission_id where ur.user_id = auth.uid() and p.scope = 'design:review_programs'))
);

create policy "Audience roles can read design assets" on design_assets for select using (
  exists (select 1 from user_roles ur join role_permissions rp on rp.role_id = ur.role_id join permissions p on p.id = rp.permission_id where ur.user_id = auth.uid() and p.scope = 'design:manage')
  or (status in ('approved', 'published') and audience in ('marketing', 'shared') and exists (select 1 from user_roles ur join role_permissions rp on rp.role_id = ur.role_id join permissions p on p.id = rp.permission_id where ur.user_id = auth.uid() and p.scope = 'design:read_marketing'))
  or (status in ('approved', 'published') and audience in ('programs', 'student_success', 'shared') and exists (select 1 from user_roles ur join role_permissions rp on rp.role_id = ur.role_id join permissions p on p.id = rp.permission_id where ur.user_id = auth.uid() and p.scope = 'design:read_programs'))
  or (status = 'in_review' and audience = 'marketing' and exists (select 1 from user_roles ur join role_permissions rp on rp.role_id = ur.role_id join permissions p on p.id = rp.permission_id where ur.user_id = auth.uid() and p.scope = 'design:review_marketing'))
  or (status = 'in_review' and audience in ('programs', 'student_success') and exists (select 1 from user_roles ur join role_permissions rp on rp.role_id = ur.role_id join permissions p on p.id = rp.permission_id where ur.user_id = auth.uid() and p.scope = 'design:review_programs'))
);

create policy "Authorized roles can read design asset files" on design_asset_files for select using (
  exists (select 1 from design_assets a where a.id = asset_id)
);
create policy "Authorized roles can read design asset versions" on design_asset_versions for select using (
  exists (select 1 from design_assets a where a.id = asset_id)
);
create policy "Authorized roles can read design asset events" on design_asset_events for select using (
  exists (select 1 from design_assets a where a.id = asset_id)
);
create policy "Authorized roles can read design template versions" on design_template_versions for select using (
  exists (select 1 from design_templates t where t.id = template_id)
);
create policy "Authorized roles can read design template events" on design_template_events for select using (
  exists (select 1 from design_templates t where t.id = template_id)
);

-- Keep existing foundation review queues aligned with the audience boundary:
-- shared items are readable cross-team only after approval.
drop policy if exists "Designer and audience roles can read design documents" on design_system_documents;
create policy "Designer and audience roles can read design documents" on design_system_documents for select using (
  exists (select 1 from user_roles ur join role_permissions rp on rp.role_id = ur.role_id join permissions p on p.id = rp.permission_id where ur.user_id = auth.uid() and p.scope = 'design:manage')
  or (status = 'approved' and audience in ('marketing', 'shared') and exists (select 1 from user_roles ur join role_permissions rp on rp.role_id = ur.role_id join permissions p on p.id = rp.permission_id where ur.user_id = auth.uid() and p.scope = 'design:read_marketing'))
  or (status = 'approved' and audience in ('programs', 'student_success', 'shared') and exists (select 1 from user_roles ur join role_permissions rp on rp.role_id = ur.role_id join permissions p on p.id = rp.permission_id where ur.user_id = auth.uid() and p.scope = 'design:read_programs'))
  or (status = 'in_review' and audience = 'marketing' and exists (select 1 from user_roles ur join role_permissions rp on rp.role_id = ur.role_id join permissions p on p.id = rp.permission_id where ur.user_id = auth.uid() and p.scope = 'design:review_marketing'))
  or (status = 'in_review' and audience in ('programs', 'student_success') and exists (select 1 from user_roles ur join role_permissions rp on rp.role_id = ur.role_id join permissions p on p.id = rp.permission_id where ur.user_id = auth.uid() and p.scope = 'design:review_programs'))
);

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values (
  'design-assets',
  'design-assets',
  false,
  52428800,
  array['image/png', 'image/jpeg', 'image/webp', 'application/pdf', 'video/mp4']
)
on conflict (id) do update set
  public = false,
  file_size_limit = excluded.file_size_limit,
  allowed_mime_types = excluded.allowed_mime_types;

-- ===== 0026_designer_ai_canva_funnels.sql =====
-- /home/obed/Documents/Eny_consulting/Eny_consulting/supabase/migrations/0026_designer_ai_canva_funnels.sql

insert into permissions (scope) values
  ('design:ai'),
  ('design:canva')
on conflict (scope) do nothing;

insert into role_permissions (role_id, permission_id)
select r.id, p.id
from roles r
cross join permissions p
where r.name in ('graphic_designer', 'ceo')
  and p.scope in ('design:ai', 'design:canva')
on conflict do nothing;

alter table design_templates
  add column if not exists canva_dataset jsonb not null default '{}'::jsonb;

alter table design_assets
  add column if not exists generation_prompt text,
  add column if not exists generation_sources jsonb not null default '[]'::jsonb,
  add column if not exists generation_draft jsonb not null default '{}'::jsonb,
  add column if not exists canva_job_id text,
  add column if not exists external_design_id text,
  add column if not exists external_design_url text,
  add column if not exists external_edit_url text,
  add column if not exists external_view_url text,
  add column if not exists external_thumbnail_url text,
  add column if not exists external_urls_expires_at timestamptz,
  add column if not exists export_job_id text;

create table if not exists canva_oauth_states (
  id uuid primary key default gen_random_uuid(),
  state_hash text not null unique,
  verifier_encrypted text not null,
  user_id uuid not null references auth.users(id) on delete cascade,
  expires_at timestamptz not null,
  used_at timestamptz,
  created_at timestamptz not null default now()
);

create table if not exists canva_connections (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null unique references auth.users(id) on delete cascade,
  access_token_encrypted text not null,
  refresh_token_encrypted text not null,
  token_expires_at timestamptz not null,
  scopes text[] not null default '{}'::text[],
  canva_user_id text,
  canva_team_id text,
  status text not null default 'connected' check (status in ('connected', 'revoked', 'error')),
  connected_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists design_ai_drafts (
  id uuid primary key default gen_random_uuid(),
  request_id uuid not null references design_requests(id) on delete cascade,
  audience text not null check (audience in ('marketing', 'programs', 'student_success')),
  title text not null,
  visual_direction text not null,
  copy_variants jsonb not null default '[]'::jsonb,
  template_suggestions jsonb not null default '[]'::jsonb,
  source_documents jsonb not null default '[]'::jsonb,
  prompt text not null,
  status text not null default 'draft' check (status in ('draft', 'selected', 'discarded')),
  created_by uuid not null references auth.users(id) on delete restrict,
  created_at timestamptz not null default now()
);

create table if not exists design_funnels (
  id uuid primary key default gen_random_uuid(),
  funnel_key text not null unique,
  title text not null,
  audience text not null default 'marketing' check (audience = 'marketing'),
  provider text not null default 'webflow' check (provider = 'webflow'),
  site_id text,
  collection_id text,
  page_id text,
  collection_item_id text,
  public_url text,
  conversion_events jsonb not null default '[]'::jsonb,
  status text not null default 'draft' check (status in ('draft', 'in_review', 'approved', 'published', 'archived')),
  owner_id uuid not null references auth.users(id) on delete restrict,
  created_by uuid not null references auth.users(id) on delete restrict,
  approved_by uuid references auth.users(id) on delete set null,
  approved_at timestamptz,
  published_by uuid references auth.users(id) on delete set null,
  published_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists design_funnel_variants (
  id uuid primary key default gen_random_uuid(),
  funnel_id uuid not null references design_funnels(id) on delete cascade,
  version integer not null,
  variant_key text not null,
  title text not null,
  content_json jsonb not null,
  form_fields jsonb not null default '[]'::jsonb,
  conversion_event text not null,
  status text not null default 'draft' check (status in ('draft', 'in_review', 'approved', 'published', 'superseded', 'rejected')),
  external_item_id text,
  previous_published_snapshot jsonb not null default '{}'::jsonb,
  created_by uuid not null references auth.users(id) on delete restrict,
  approved_by uuid references auth.users(id) on delete set null,
  approved_at timestamptz,
  published_by uuid references auth.users(id) on delete set null,
  published_at timestamptz,
  created_at timestamptz not null default now(),
  unique (funnel_id, version, variant_key)
);

create table if not exists design_funnel_events (
  id uuid primary key default gen_random_uuid(),
  funnel_id uuid not null references design_funnels(id) on delete cascade,
  variant_id uuid references design_funnel_variants(id) on delete set null,
  actor_id uuid not null references auth.users(id) on delete restrict,
  event_type text not null,
  details jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now()
);

create table if not exists design_provider_events (
  id uuid primary key default gen_random_uuid(),
  provider text not null,
  entity_type text not null,
  entity_id uuid,
  actor_id uuid not null references auth.users(id) on delete restrict,
  event_type text not null,
  status text not null,
  details jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now()
);

create index if not exists design_ai_drafts_request_idx on design_ai_drafts(request_id, created_at desc);
create index if not exists design_funnels_status_idx on design_funnels(status, updated_at desc);
create index if not exists design_funnel_variants_status_idx on design_funnel_variants(funnel_id, status, version desc);
create index if not exists design_funnel_events_history_idx on design_funnel_events(funnel_id, created_at desc);
create index if not exists design_provider_events_history_idx on design_provider_events(provider, entity_type, entity_id, created_at desc);

alter table canva_oauth_states enable row level security;
alter table canva_connections enable row level security;
alter table design_ai_drafts enable row level security;
alter table design_funnels enable row level security;
alter table design_funnel_variants enable row level security;
alter table design_funnel_events enable row level security;
alter table design_provider_events enable row level security;

-- No client-side SELECT policy for OAuth state or connection rows. Tokens and PKCE verifier
-- are accessible only through the backend database connection/service role.

create policy "Designer can read design AI drafts" on design_ai_drafts for select using (
  exists (select 1 from user_roles ur join role_permissions rp on rp.role_id = ur.role_id join permissions p on p.id = rp.permission_id where ur.user_id = auth.uid() and p.scope = 'design:manage')
);

create policy "Designer and marketing leads can read marketing funnels" on design_funnels for select using (
  exists (select 1 from user_roles ur join role_permissions rp on rp.role_id = ur.role_id join permissions p on p.id = rp.permission_id where ur.user_id = auth.uid() and p.scope in ('design:manage', 'design:funnels', 'design:review_marketing'))
);
create policy "Designer and marketing leads can read funnel variants" on design_funnel_variants for select using (
  exists (
    select 1 from design_funnels f
    join user_roles ur on ur.user_id = auth.uid()
    join role_permissions rp on rp.role_id = ur.role_id
    join permissions p on p.id = rp.permission_id
    where f.id = funnel_id and p.scope in ('design:manage', 'design:funnels', 'design:review_marketing')
  )
);
create policy "Designer and marketing leads can read funnel events" on design_funnel_events for select using (
  exists (
    select 1 from design_funnels f
    join user_roles ur on ur.user_id = auth.uid()
    join role_permissions rp on rp.role_id = ur.role_id
    join permissions p on p.id = rp.permission_id
    where f.id = funnel_id and p.scope in ('design:manage', 'design:funnels', 'design:review_marketing')
  )
);

create policy "Designer can read provider audit events" on design_provider_events for select using (
  exists (select 1 from user_roles ur join role_permissions rp on rp.role_id = ur.role_id join permissions p on p.id = rp.permission_id where ur.user_id = auth.uid() and p.scope = 'design:manage')
);

-- ===== 0027_funnel_measurements_program_materials.sql =====
-- /home/obed/Documents/Eny_consulting/Eny_consulting/supabase/migrations/0027_funnel_measurements_program_materials.sql

insert into permissions (scope)
values
  ('design:analytics')
on conflict (scope) do nothing;

insert into role_permissions (role_id, permission_id)
select r.id, p.id
from roles r
cross join permissions p
where r.name in ('marketing_lead', 'graphic_designer', 'ceo')
  and p.scope = 'design:analytics'
on conflict do nothing;

create table if not exists design_funnel_measurements (
  id uuid primary key default gen_random_uuid(),
  funnel_id uuid not null references design_funnels(id) on delete cascade,
  variant_id uuid references design_funnel_variants(id) on delete set null,
  source text not null default 'direct',
  provider text not null default 'webflow',
  campaign_name text,
  session_key text,
  referral_url text,
  event_type text not null,
  conversion_event text,
  conversion_value integer not null default 0,
  details jsonb not null default '{}'::jsonb,
  observed_at timestamptz not null default now(),
  created_at timestamptz not null default now()
);

create table if not exists design_funnel_experiments (
  id uuid primary key default gen_random_uuid(),
  funnel_id uuid not null references design_funnels(id) on delete cascade,
  name text not null,
  goal_event text not null,
  hypothesis text not null,
  status text not null default 'draft' check (status in ('draft', 'approved', 'running', 'paused', 'rejected')),
  traffic_split integer not null default 50,
  control_variant_id uuid not null references design_funnel_variants(id) on delete restrict,
  treatment_variant_id uuid not null references design_funnel_variants(id) on delete restrict,
  winner_variant_id uuid references design_funnel_variants(id) on delete set null,
  created_by uuid not null references auth.users(id) on delete restrict,
  approved_by uuid references auth.users(id) on delete set null,
  approved_at timestamptz,
  started_at timestamptz,
  ended_at timestamptz,
  notes text,
  metadata jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now()
);

create table if not exists program_material_templates (
  id uuid primary key default gen_random_uuid(),
  template_key text not null unique,
  title text not null,
  category text not null,
  audience text not null check (audience in ('programs', 'student_success', 'shared')),
  provider text not null default 'manual',
  status text not null default 'draft' check (status in ('draft', 'in_review', 'approved', 'archived')),
  allowed_fields jsonb not null default '[]'::jsonb,
  required_fields jsonb not null default '[]'::jsonb,
  template_json jsonb not null default '{}'::jsonb,
  usage_rights jsonb not null default '{}'::jsonb,
  version integer not null default 1,
  created_by uuid not null references auth.users(id) on delete restrict,
  updated_by uuid not null references auth.users(id) on delete restrict,
  approved_by uuid references auth.users(id) on delete set null,
  approved_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists program_material_instances (
  id uuid primary key default gen_random_uuid(),
  template_id uuid not null references program_material_templates(id) on delete cascade,
  title text not null,
  audience text not null check (audience in ('programs', 'student_success', 'shared')),
  status text not null default 'draft' check (status in ('draft', 'in_review', 'approved', 'published', 'archived')),
  payload jsonb not null default '{}'::jsonb,
  allow_student_pii text not null default 'false',
  created_by uuid not null references auth.users(id) on delete restrict,
  approved_by uuid references auth.users(id) on delete set null,
  published_by uuid references auth.users(id) on delete set null,
  published_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create index if not exists design_funnel_measurements_idx
  on design_funnel_measurements(funnel_id, observed_at desc);

create index if not exists design_funnel_experiments_idx
  on design_funnel_experiments(funnel_id, status, created_at desc);

create index if not exists program_material_templates_idx
  on program_material_templates(audience, status, updated_at desc);

create index if not exists program_material_instances_idx
  on program_material_instances(template_id, status, created_at desc);

alter table design_funnel_measurements enable row level security;
alter table design_funnel_experiments enable row level security;
alter table program_material_templates enable row level security;
alter table program_material_instances enable row level security;

create policy "Designer and funnel owners can read measurement telemetry" on design_funnel_measurements for select using (
  exists (
    select 1 from design_funnels f
    join user_roles ur on ur.user_id = auth.uid()
    join role_permissions rp on rp.role_id = ur.role_id
    join permissions p on p.id = rp.permission_id
    where f.id = funnel_id and p.scope in ('design:manage', 'design:analytics')
  )
  or exists (
    select 1 from design_funnels f where f.id = funnel_id and f.owner_id = auth.uid()
  )
);

create policy "Designer and marketing roles can read experiments" on design_funnel_experiments for select using (
  exists (
    select 1 from user_roles ur join role_permissions rp on rp.role_id = ur.role_id join permissions p on p.id = rp.permission_id
    where ur.user_id = auth.uid() and p.scope in ('design:manage', 'design:analytics', 'design:review_marketing')
  )
);

create policy "Programs roles can read approved material templates" on program_material_templates for select using (
  status = 'approved' and (
    exists (
      select 1 from user_roles ur join role_permissions rp on rp.role_id = ur.role_id join permissions p on p.id = rp.permission_id
      where ur.user_id = auth.uid() and p.scope = 'design:read_programs'
    )
    or exists (
      select 1 from user_roles ur join role_permissions rp on rp.role_id = ur.role_id join permissions p on p.id = rp.permission_id
      where ur.user_id = auth.uid() and p.scope = 'design:manage'
    )
  )
);

create policy "Programs roles can read approved material instances" on program_material_instances for select using (
  status = 'published' and (
    exists (
      select 1 from user_roles ur join role_permissions rp on rp.role_id = ur.role_id join permissions p on p.id = rp.permission_id
      where ur.user_id = auth.uid() and p.scope = 'design:read_programs'
    )
    or exists (
      select 1 from user_roles ur join role_permissions rp on rp.role_id = ur.role_id join permissions p on p.id = rp.permission_id
      where ur.user_id = auth.uid() and p.scope = 'design:manage'
    )
  )
);

-- ===== 0028_videographer_rbac.sql =====
-- /home/obed/Documents/Eny_consulting/Eny_consulting/supabase/migrations/0028_videographer_rbac.sql

insert into roles (name) values ('videographer')
on conflict (name) do nothing;

insert into permissions (scope) values
  ('video:read'),
  ('video:upload'),
  ('video:edit'),
  ('video:approve'),
  ('video:publish'),
  ('marketing:content:read'),
  ('marketing:content:write')
on conflict (scope) do nothing;

-- Videographers can own the production cycle from raw upload through approved social cutdowns.
insert into role_permissions (role_id, permission_id)
select r.id, p.id
from roles r
cross join permissions p
where r.name = 'videographer'
  and p.scope in (
    'video:read',
    'video:upload',
    'video:edit',
    'video:approve',
    'video:publish',
    'marketing:content:read',
    'marketing:content:write'
  )
on conflict do nothing;

-- Marketing roles can review and repurpose video work as part of campaign operations.
insert into role_permissions (role_id, permission_id)
select r.id, p.id
from roles r
cross join permissions p
where r.name in ('marketing', 'marketing_lead')
  and p.scope in ('video:read', 'marketing:content:read', 'marketing:content:write')
on conflict do nothing;

-- Marketing leads can approve and publish final video-ready outputs.
insert into role_permissions (role_id, permission_id)
select r.id, p.id
from roles r
cross join permissions p
where r.name = 'marketing_lead'
  and p.scope in ('video:approve', 'video:publish')
on conflict do nothing;

-- CEO retains all department access.
insert into role_permissions (role_id, permission_id)
select r.id, p.id
from roles r
cross join permissions p
where r.name = 'ceo'
  and p.scope like 'video:%'
on conflict do nothing;

insert into role_permissions (role_id, permission_id)
select r.id, p.id
from roles r
cross join permissions p
where r.name = 'ceo'
  and p.scope in ('marketing:content:read', 'marketing:content:write')
on conflict do nothing;

-- ===== 0029_videographer_integrations.sql =====
-- /home/obed/Documents/Eny_consulting/Eny_consulting/supabase/migrations/0029_videographer_integrations.sql

alter table marketing_video_assets
  add column if not exists team text not null default 'marketing',
  add column if not exists audience text not null default 'marketing';

create index if not exists marketing_video_assets_team_audience_idx
  on marketing_video_assets(team, audience, created_at desc);

-- Videographers may connect their own Canva account for approved supporting graphics.
insert into role_permissions (role_id, permission_id)
select r.id, p.id
from roles r
cross join permissions p
where r.name = 'videographer'
  and p.scope = 'design:canva'
on conflict do nothing;

-- ===== 0030_videographer_team_access.sql =====
-- /home/obed/Documents/Eny_consulting/Eny_consulting/supabase/migrations/0030_videographer_team_access.sql

insert into permissions (scope) values
  ('video:team:read:videographer'),
  ('video:team:read:marketing'),
  ('video:team:read:programs'),
  ('video:team:read:student_success')
on conflict (scope) do nothing;

-- The Videographer role can work only with its department's assets.
insert into role_permissions (role_id, permission_id)
select r.id, p.id
from roles r
cross join permissions p
where r.name = 'videographer'
  and p.scope = 'video:team:read:videographer'
on conflict do nothing;

-- Marketing staff can access Marketing video assets, not other department libraries.
insert into role_permissions (role_id, permission_id)
select r.id, p.id
from roles r
cross join permissions p
where r.name in ('marketing', 'marketing_lead')
  and p.scope = 'video:team:read:marketing'
on conflict do nothing;

-- CEO has cross-department video visibility.
insert into role_permissions (role_id, permission_id)
select r.id, p.id
from roles r
cross join permissions p
where r.name = 'ceo'
  and p.scope like 'video:team:read:%'
on conflict do nothing;

-- ===== 0031_customer_success_rbac.sql =====
-- C:\Users\Melody\Documents\ENY-OS\supabase\migrations\0031_customer_success_rbac.sql

insert into role_permissions (role_id, permission_id)
select r.id, p.id
from roles r
cross join permissions p
where r.name = 'customer_success'
  and p.scope in ('students:read', 'students:write')
on conflict do nothing;

insert into role_permissions (role_id, permission_id)
select r.id, p.id
from roles r
cross join permissions p
where r.name = 'ceo'
  and p.scope in (
    'students:read',
    'students:write',
    'design:workspace',
    'design:read_programs',
    'design:request'
  )
on conflict do nothing;

-- ===== 0032_programs_manager_student_read.sql =====
-- C:\Users\Melody\Documents\ENY-OS\supabase\migrations\0032_programs_manager_student_read.sql

insert into role_permissions (role_id, permission_id)
select r.id, p.id
from roles r
cross join permissions p
where r.name in ('programs_manager', 'ceo')
  and p.scope = 'students:read'
on conflict do nothing;

-- ===== 0033_customer_success_least_privilege.sql =====
-- /home/obed/Documents/Eny_consulting/Eny_consulting/supabase/migrations/0033_customer_success_least_privilege.sql

insert into permissions (scope) values
  ('payments:kajabi:read'),
  ('payments:paystack:read'),
  ('payments:verify'),
  ('students:attendance:read'),
  ('students:attendance:write'),
  ('students:assignments:read'),
  ('students:intervention:review'),
  ('students:intervention:approve'),
  ('students:course_access:request'),
  ('students:course_access:grant'),
  ('students:course_access:approve')
on conflict (scope) do nothing;

delete from role_permissions rp
using roles r, permissions p
where rp.role_id = r.id
  and rp.permission_id = p.id
  and r.name = 'customer_success'
  and p.scope = 'students:write';

insert into role_permissions (role_id, permission_id)
select r.id, p.id
from roles r
cross join permissions p
where r.name in ('customer_success', 'programs_manager', 'business_support')
  and p.scope in ('payments:kajabi:read', 'payments:paystack:read')
on conflict do nothing;

insert into role_permissions (role_id, permission_id)
select r.id, p.id
from roles r
cross join permissions p
where r.name = 'business_support'
  and p.scope in ('payments:verify', 'students:course_access:grant')
on conflict do nothing;

insert into role_permissions (role_id, permission_id)
select r.id, p.id
from roles r
cross join permissions p
where r.name in ('customer_success', 'programs_manager')
  and p.scope in (
    'students:attendance:read',
    'students:assignments:read',
    'students:intervention:review'
  )
on conflict do nothing;

insert into role_permissions (role_id, permission_id)
select r.id, p.id
from roles r
cross join permissions p
where r.name = 'customer_success'
  and p.scope in ('students:attendance:write', 'students:course_access:request')
on conflict do nothing;

insert into role_permissions (role_id, permission_id)
select r.id, p.id
from roles r
cross join permissions p
where r.name = 'programs_manager'
  and p.scope in ('students:intervention:approve', 'students:course_access:approve')
on conflict do nothing;

insert into role_permissions (role_id, permission_id)
select r.id, p.id
from roles r
cross join permissions p
where r.name = 'ceo'
  and p.scope in (
    'payments:kajabi:read',
    'payments:paystack:read',
    'payments:verify',
    'students:attendance:read',
    'students:attendance:write',
    'students:assignments:read',
    'students:intervention:review',
    'students:intervention:approve',
    'students:course_access:request',
    'students:course_access:grant',
    'students:course_access:approve'
  )
on conflict do nothing;

-- ===== 0034_business_support_phase_one_two_rbac.sql =====
-- C:\Users\Melody\Documents\ENY-OS\supabase\migrations\0034_business_support_phase_one_two_rbac.sql

-- Add only the read-only landing permission for the future Business Support module.
insert into permissions (scope)
values ('business_support:dashboard:read')
on conflict (scope) do nothing;

insert into role_permissions (role_id, permission_id)
select r.id, p.id
from roles r
cross join permissions p
where r.name in ('business_support', 'ceo')
  and p.scope = 'business_support:dashboard:read'
on conflict do nothing;

-- ===== 0035_business_support_pilot_reviews.sql =====
-- C:\Users\Melody\Documents\ENY-OS\supabase\migrations\0035_business_support_pilot_reviews.sql

insert into permissions (scope) values
  ('business_support:pilot:read'),
  ('business_support:pilot:write')
on conflict (scope) do nothing;

insert into role_permissions (role_id, permission_id)
select r.id, p.id
from roles r
cross join permissions p
where r.name in ('business_support', 'ceo')
  and p.scope in ('business_support:pilot:read', 'business_support:pilot:write')
on conflict do nothing;

insert into role_permissions (role_id, permission_id)
select r.id, p.id
from roles r
cross join permissions p
where r.name = 'programs_manager'
  and p.scope in ('business_support:dashboard:read', 'business_support:pilot:read')
on conflict do nothing;

create table if not exists business_support_pilot_reviews (
  id uuid primary key,
  scenario text not null check (scenario in (
    'shadow_output',
    'provider_unavailable',
    'malformed_or_duplicate_webhook',
    'delayed_payment_evidence',
    'missing_recording',
    'rejected_action'
  )),
  workflow_name text check (workflow_name is null or workflow_name in (
    'eny-prog-onboard',
    'eny-prog-monitor'
  )),
  result text not null check (result in ('expected', 'unexpected', 'not_run')),
  false_positive boolean,
  missing_data boolean,
  processing_seconds integer check (processing_seconds is null or processing_seconds >= 0),
  escalation_quality smallint check (escalation_quality is null or escalation_quality between 1 and 5),
  reviewer_user_id uuid not null references auth.users(id) on delete restrict,
  created_at timestamptz not null default now(),
  check (scenario <> 'shadow_output' or workflow_name is not null)
);

create index if not exists business_support_pilot_reviews_created_idx
  on business_support_pilot_reviews(created_at desc);

alter table business_support_pilot_reviews enable row level security;
drop policy if exists "service role manages business support pilot reviews" on business_support_pilot_reviews;
create policy "service role manages business support pilot reviews"
on business_support_pilot_reviews for all to service_role
using (true)
with check (true);

revoke all on business_support_pilot_reviews from anon, authenticated;
grant select, insert on business_support_pilot_reviews to service_role;

-- ===== 0036_business_support_payment_verifications.sql =====
-- C:\Users\Melody\Documents\ENY-OS\supabase\migrations\0036_business_support_payment_verifications.sql

create table if not exists payment_verification_events (
  id uuid primary key default gen_random_uuid(),
  provider text not null check (provider = 'paystack'),
  transaction_reference text not null,
  verification_status text not null check (verification_status in ('verified', 'not_confirmed')),
  provider_status text not null,
  reviewer_user_id uuid not null references auth.users(id) on delete restrict,
  idempotency_key uuid not null unique,
  created_at timestamptz not null default now()
);

create index if not exists payment_verification_events_reference_idx
  on payment_verification_events(provider, transaction_reference, created_at desc);

alter table payment_verification_events enable row level security;
drop policy if exists "service role reads payment verification events" on payment_verification_events;
create policy "service role reads payment verification events"
on payment_verification_events for select to service_role
using (true);
drop policy if exists "service role appends payment verification events" on payment_verification_events;
create policy "service role appends payment verification events"
on payment_verification_events for insert to service_role
with check (true);

revoke all on payment_verification_events from anon, authenticated;
grant select, insert on payment_verification_events to service_role;

-- ===== 0037_business_support_contract_status_read.sql =====
-- C:\Users\Melody\Documents\ENY-OS\supabase\migrations\0037_business_support_contract_status_read.sql

insert into permissions (scope)
values ('business_support:contracts:read')
on conflict (scope) do nothing;

insert into role_permissions (role_id, permission_id)
select r.id, p.id
from roles r
cross join permissions p
where r.name in ('business_support', 'ceo', 'programs_manager')
  and p.scope = 'business_support:contracts:read'
on conflict do nothing;-- C:\Users\Melody\Documents\ENY-OS\supabase\migrations\0037_business_support_contract_status_read.sql

insert into permissions (scope)
values ('business_support:contracts:read')
on conflict (scope) do nothing;

insert into role_permissions (role_id, permission_id)
select r.id, p.id
from roles r
cross join permissions p
where r.name in ('business_support', 'ceo', 'programs_manager')
  and p.scope = 'business_support:contracts:read'
on conflict do nothing;

-- ===== 0038_ai_chat_all_roles.sql =====
-- C:\Users\Melody\Documents\ENY-OS\supabase\migrations\0038_ai_chat_all_roles.sql

insert into role_permissions (role_id, permission_id)
select r.id, p.id
from roles r
cross join permissions p
where p.scope = 'ai:chat'
on conflict do nothing;

-- ===== 0039_design_system_document_provider.sql =====
-- /home/obed/Documents/Eny_consulting/Eny_consulting/supabase/migrations/0039_design_system_document_provider.sql

alter table design_system_documents
  add column if not exists provider text not null default 'manual_upload';

-- ===== 0039_shared_calendar_read_permissions.sql =====
-- C:/Users/Melody/Documents/ENY-OS/supabase/migrations/0039_shared_calendar_read_permissions.sql

insert into permissions (scope) values
  ('calendar:read')
on conflict (scope) do nothing;

insert into role_permissions (role_id, permission_id)
select r.id, p.id
from roles r
cross join permissions p
where r.name in ('ceo', 'executive_assistant', 'marketing', 'marketing_lead')
  and p.scope = 'calendar:read'
on conflict do nothing;

-- ===== 0040_shared_canva_connection.sql =====
-- /home/obed/Documents/Eny_consulting/Eny_consulting/supabase/migrations/0040_shared_canva_connection.sql

-- Retain the most recently updated connection from earlier per-user deployments.
delete from canva_connections older
using canva_connections newer
where older.updated_at < newer.updated_at
   or (older.updated_at = newer.updated_at and older.id < newer.id);

alter table canva_connections
  drop constraint if exists canva_connections_user_id_key,
  drop constraint if exists canva_connections_user_id_fkey,
  alter column user_id drop not null;

alter table canva_connections
  add constraint canva_connections_user_id_fkey
    foreign key (user_id) references auth.users(id) on delete set null,
  add column shared_slot smallint not null default 1,
  add constraint canva_connections_shared_slot_check check (shared_slot = 1),
  add constraint canva_connections_shared_slot_key unique (shared_slot);

-- ===== 0041_canva_oauth_return_url.sql =====
-- /home/obed/Documents/Eny_consulting/Eny_consulting/supabase/migrations/0041_canva_oauth_return_url.sql

alter table canva_oauth_states
  add column if not exists post_connect_redirect text;

-- ===== 0042_ceo_user_management.sql =====
-- /home/obed/Documents/Eny_consulting/Eny_consulting/supabase/migrations/0042_ceo_user_management.sql
-- Restrict account-role assignment to users with the CEO role.
insert into permissions (scope)
values ('users:manage')
on conflict (scope) do nothing;

insert into role_permissions (role_id, permission_id)
select r.id, p.id
from roles r
cross join permissions p
where r.name = 'ceo'
  and p.scope = 'users:manage'
on conflict do nothing;

-- ===== 0043_sales_lead_intake.sql =====
-- /home/obed/Documents/Eny_consulting/supabase/migrations/0043_sales_lead_intake.sql
insert into roles (name) values ('sales')
on conflict (name) do nothing;

insert into permissions (scope) values ('ai:chat')
on conflict (scope) do nothing;

insert into role_permissions (role_id, permission_id)
select r.id, p.id
from roles r
cross join permissions p
where r.name = 'sales'
  and p.scope in ('leads:read', 'leads:write', 'pipeline:read', 'ai:chat')
on conflict do nothing;

create table if not exists ghl_lead_intake (
  id uuid primary key default gen_random_uuid(),
  contact_id text not null unique,
  source text,
  status text not null default 'pending_review',
  approval_id uuid references cohort_approvals(id) on delete set null,
  received_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create index if not exists ghl_lead_intake_review_idx
  on ghl_lead_intake(status, received_at desc);

alter table ghl_lead_intake enable row level security;

drop policy if exists "Sales and Enrollment can view lead intake" on ghl_lead_intake;
create policy "Sales and Enrollment can view lead intake"
on ghl_lead_intake for select
using (
  exists (
    select 1
    from user_roles ur
    join roles r on r.id = ur.role_id
    where ur.user_id = auth.uid()
      and r.name in ('ceo', 'enrollment', 'sales')
  )
);

drop policy if exists "Authenticated Sales and Enrollment can manage lead intake" on ghl_lead_intake;
create policy "Authenticated Sales and Enrollment can manage lead intake"
on ghl_lead_intake for all
using (
  exists (
    select 1
    from user_roles ur
    join roles r on r.id = ur.role_id
    where ur.user_id = auth.uid()
      and r.name in ('ceo', 'enrollment', 'sales')
  )
)
with check (
  exists (
    select 1
    from user_roles ur
    join roles r on r.id = ur.role_id
    where ur.user_id = auth.uid()
      and r.name in ('ceo', 'enrollment', 'sales')
  )
);

drop policy if exists "Sales users can view operational alerts" on operational_alerts;
create policy "Sales users can view operational alerts"
on operational_alerts for select
using (
  exists (
    select 1
    from user_roles ur
    join roles r on r.id = ur.role_id
    where ur.user_id = auth.uid()
      and r.name in ('ceo', 'enrollment', 'sales')
  )
);

alter table batch_execution_results
  add column if not exists score_reasoning text,
  add column if not exists score_factors jsonb,
  add column if not exists score_evidence jsonb,
  add column if not exists score_unknowns jsonb,
  add column if not exists next_best_action text;

comment on column batch_execution_results.score_reasoning is 'Evidence-based scoring explanation returned by the approved scoring contract.';
comment on column batch_execution_results.score_factors is 'Normalized intent, fit, and engagement component scores used to calculate score.';
comment on column batch_execution_results.score_evidence is 'Evidence strings used by the AI scoring decision.';
comment on column batch_execution_results.score_unknowns is 'Scoring dimensions that lacked sufficient evidence.';
comment on column batch_execution_results.next_best_action is 'Suggested human next action; it does not trigger outreach.';

-- ===== 0044_social_platform_analytics.sql =====
-- /home/obed/Documents/Eny_consulting/Eny_consulting/supabase/migrations/0044_social_platform_analytics.sql

create table if not exists social_posts (
  id uuid primary key default gen_random_uuid(),
  platform text not null check (platform in ('linkedin', 'instagram', 'facebook', 'x', 'tiktok', 'youtube')),
  account_id text not null,
  external_post_id text not null,
  content_id uuid references marketing_content_items(id) on delete set null,
  delivery_id uuid references marketing_deliveries(id) on delete set null,
  text text,
  permalink text,
  media_type text,
  published_at timestamptz not null,
  metadata_json jsonb not null default '{}'::jsonb,
  created_by uuid not null references auth.users(id) on delete restrict,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint social_posts_external_identity_key unique (platform, account_id, external_post_id)
);

create table if not exists social_metric_observations (
  id uuid primary key default gen_random_uuid(),
  post_id uuid not null references social_posts(id) on delete cascade,
  metric_key text not null check (metric_key in (
    'impressions', 'reach', 'likes', 'comments', 'shares', 'saves', 'clicks',
    'views', 'watch_time_seconds'
  )),
  metric_value numeric not null check (metric_value >= 0),
  unit text not null default 'count',
  provider text not null,
  source text not null,
  observed_at timestamptz not null,
  metadata_json jsonb not null default '{}'::jsonb,
  created_by uuid not null references auth.users(id) on delete restrict,
  created_at timestamptz not null default now(),
  constraint social_metric_observations_snapshot_key unique (post_id, metric_key, observed_at)
);

create index if not exists social_posts_platform_published_idx
  on social_posts(platform, published_at desc);
create index if not exists social_metric_observations_post_metric_idx
  on social_metric_observations(post_id, metric_key, observed_at desc);

alter table social_posts enable row level security;
alter table social_metric_observations enable row level security;

create policy "Authenticated users can view social posts"
  on social_posts for select using (auth.uid() is not null);
create policy "Authenticated users can view social metric observations"
  on social_metric_observations for select using (auth.uid() is not null);

-- ===== 0045_ai_platform_context.sql =====
-- /home/obed/Documents/Eny_consulting/Eny_consulting/supabase/migrations/0045_ai_platform_context.sql

insert into permissions (scope)
values ('knowledge:read_all'), ('platform:read')
on conflict (scope) do nothing;

insert into role_permissions (role_id, permission_id)
select r.id, p.id
from roles r
cross join permissions p
where r.name = 'ceo'
  and p.scope in ('knowledge:read_all', 'platform:read')
on conflict do nothing;

-- ===== 0046_ai_message_context_scopes.sql =====
-- /home/obed/Documents/Eny_consulting/Eny_consulting/supabase/migrations/0046_ai_message_context_scopes.sql

alter table ai_messages
  add column if not exists context_scopes jsonb not null default '[]'::jsonb;

-- Before scopes were recorded, every chat received CRM contact context.
-- Require current CRM permissions before exposing any legacy assistant reply.
update ai_messages
set context_scopes = '["leads:read", "pipeline:read"]'::jsonb
where role = 'assistant'
  and context_scopes = '[]'::jsonb;

-- ===== 0047_ai_assistant_memory_actions.sql =====
-- /home/obed/Documents/Eny_consulting/Eny_consulting/supabase/migrations/0047_ai_assistant_memory_actions.sql

create table if not exists ai_user_memory (
  user_id uuid primary key references auth.users(id) on delete cascade,
  preferences jsonb not null default '{}'::jsonb,
  updated_at timestamptz not null default now()
);

create table if not exists ai_action_proposals (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  workflow_name text not null,
  summary text not null,
  payload jsonb not null default '{}'::jsonb,
  status text not null default 'pending'
    check (status in ('pending', 'approved', 'executing', 'rejected', 'executed', 'failed', 'expired')),
  approved_by uuid references auth.users(id) on delete set null,
  approved_at timestamptz,
  expires_at timestamptz not null,
  executed_at timestamptz,
  execution_result jsonb,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create index if not exists ai_action_proposals_user_status_idx
  on ai_action_proposals(user_id, status, created_at desc);
create index if not exists ai_action_proposals_expiry_idx
  on ai_action_proposals(status, expires_at);

alter table ai_user_memory enable row level security;
alter table ai_action_proposals enable row level security;

drop policy if exists "Users can manage own AI memory" on ai_user_memory;
create policy "Users can manage own AI memory" on ai_user_memory
  for all using (auth.uid() = user_id)
  with check (auth.uid() = user_id);

drop policy if exists "Users can read own AI action proposals" on ai_action_proposals;
create policy "Users can read own AI action proposals" on ai_action_proposals
  for select using (auth.uid() = user_id);

drop policy if exists "Users can create own AI action proposals" on ai_action_proposals;
create policy "Users can create own AI action proposals" on ai_action_proposals
  for insert with check (
    auth.uid() = user_id
    and status = 'pending'
    and approved_by is null
    and approved_at is null
    and executed_at is null
    and execution_result is null
  );

-- ===== 0048_creative_ai_assessment_access.sql =====
-- /home/obed/Documents/Eny_consulting/Eny_consulting/supabase/migrations/0048_creative_ai_assessment_access.sql

insert into role_permissions (role_id, permission_id)
select r.id, p.id
from roles r
join permissions p on p.scope = 'design:ai'
where r.name in ('videographer', 'marketing', 'marketing_lead')
on conflict do nothing;

-- ===== 0049_ai_action_approval_permissions.sql =====
-- /home/obed/Documents/Eny_consulting/Eny_consulting/supabase/migrations/0049_ai_action_approval_permissions.sql

insert into permissions (scope) values
  ('assistant:actions:propose'),
  ('assistant:actions:approve'),
  ('assistant:actions:execute')
on conflict (scope) do nothing;

insert into role_permissions (role_id, permission_id)
select r.id, p.id
from roles r
cross join permissions p
where r.name in ('ceo', 'programs_manager', 'customer_success')
  and p.scope in (
    'assistant:actions:propose',
    'assistant:actions:approve',
    'assistant:actions:execute'
  )
on conflict do nothing;

-- ===== 0050_qualify_knowledge_vector_operator.sql =====
-- /home/obed/Documents/Eny_consulting/Eny_consulting/supabase/migrations/0050_qualify_knowledge_vector_operator.sql

create or replace function match_knowledge_documents(
  query_embedding extensions.vector(1536),
  match_roles text[],
  match_count integer default 5
)
returns table (
  id uuid,
  title text,
  department text,
  content text,
  source text,
  metadata jsonb,
  similarity double precision
)
language sql
stable
as $$
  select
    kd.id,
    kd.title,
    kd.department,
    kd.content,
    kd.source,
    kd.metadata,
    1 - (kd.embedding OPERATOR(extensions.<=>) query_embedding) as similarity
  from knowledge_documents kd
  where kd.is_active = true
    and kd.embedding is not null
    and kd.department = any(match_roles)
  order by kd.embedding OPERATOR(extensions.<=>) query_embedding
  limit match_count;
$$;

-- ===== 0051_security_rls.sql =====
-- /home/obed/Documents/Eny_consulting/Eny_consulting/supabase/migrations/0051_security_rls.sql
-- Keep RBAC tables inaccessible to anonymous clients and prevent self-service role changes.
alter table roles enable row level security;
alter table permissions enable row level security;
alter table role_permissions enable row level security;
alter table user_roles enable row level security;

revoke all on roles, permissions, role_permissions, user_roles from public, anon;
revoke insert, update, delete, truncate, references, trigger
  on roles, permissions, role_permissions, user_roles from authenticated;
grant select on roles, permissions, role_permissions to authenticated;
grant select on user_roles to authenticated;
grant all on roles, permissions, role_permissions, user_roles to service_role;

drop policy if exists "authenticated users can read roles" on roles;
create policy "authenticated users can read roles"
  on roles for select to authenticated using (true);

drop policy if exists "authenticated users can read permissions" on permissions;
create policy "authenticated users can read permissions"
  on permissions for select to authenticated using (true);

drop policy if exists "authenticated users can read role permissions" on role_permissions;
create policy "authenticated users can read role permissions"
  on role_permissions for select to authenticated using (true);

drop policy if exists "users can read their own role assignments" on user_roles;
create policy "users can read their own role assignments"
  on user_roles for select to authenticated using (user_id = auth.uid());

revoke all on audit_logs from public, anon;
revoke insert, update, delete, truncate, references, trigger on audit_logs from authenticated;
grant select on audit_logs to authenticated;
grant all on audit_logs to service_role;

-- ===== 0052_sales_enrollment_lead_assignment.sql =====
-- C:\Users\Melody\Documents\ENY-OS\supabase\migrations\0052_sales_enrollment_lead_assignment.sql
insert into roles (name) values ('sales_lead'), ('enrollment_lead')
on conflict (name) do nothing;

insert into permissions (scope)
values ('sales:leads:assign'), ('enrollment:leads:assign')
on conflict (scope) do nothing;

insert into role_permissions (role_id, permission_id)
select r.id, p.id
from roles r
cross join permissions p
where (r.name = 'sales_lead' and p.scope in ('leads:read', 'leads:write', 'pipeline:read', 'sales:leads:assign'))
   or (r.name = 'enrollment_lead' and p.scope in ('leads:read', 'leads:write', 'pipeline:read', 'enrollment:leads:assign'))
   or (r.name = 'ceo' and p.scope in ('sales:leads:assign', 'enrollment:leads:assign'))
on conflict do nothing;

alter table batch_execution_results
  add column if not exists assigned_department text;

create index if not exists batch_execution_results_department_assignment_idx
  on batch_execution_results(assigned_department, assigned_user_id, queue_status);

update batch_execution_results result
set assigned_department = 'sales'
where result.assigned_user_id is not null
  and result.assigned_department is null
  and exists (
    select 1
    from user_roles ur
    join roles r on r.id = ur.role_id
    where ur.user_id = result.assigned_user_id
      and r.name in ('sales', 'sales_lead')
  )
  and not exists (
    select 1
    from user_roles ur
    join roles r on r.id = ur.role_id
    where ur.user_id = result.assigned_user_id
      and r.name in ('enrollment', 'enrollment_lead')
  );

update batch_execution_results result
set assigned_department = 'enrollment'
where result.assigned_user_id is not null
  and result.assigned_department is null
  and exists (
    select 1
    from user_roles ur
    join roles r on r.id = ur.role_id
    where ur.user_id = result.assigned_user_id
      and r.name in ('enrollment', 'enrollment_lead')
  )
  and not exists (
    select 1
    from user_roles ur
    join roles r on r.id = ur.role_id
    where ur.user_id = result.assigned_user_id
      and r.name in ('sales', 'sales_lead')
  );

-- ===== 0053_ghl_lead_assignments.sql =====
-- C:\Users\Melody\Documents\ENY-OS\supabase\migrations\0053_ghl_lead_assignments.sql
create table if not exists lead_assignments (
  contact_id text primary key,
  assigned_user_id uuid not null references auth.users(id) on delete cascade,
  assigned_department text not null check (assigned_department in ('sales', 'enrollment')),
  assigned_by_user_id uuid references auth.users(id) on delete set null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create index if not exists lead_assignments_owner_idx
  on lead_assignments(assigned_user_id, assigned_department);

alter table lead_assignments enable row level security;
revoke all on lead_assignments from public, anon, authenticated;
grant all on lead_assignments to service_role;

insert into lead_assignments (
  contact_id,
  assigned_user_id,
  assigned_department,
  created_at,
  updated_at
)
select distinct on (contact_id)
  contact_id,
  assigned_user_id,
  assigned_department,
  created_at,
  updated_at
from batch_execution_results
where assigned_user_id is not null
  and assigned_department in ('sales', 'enrollment')
order by contact_id, updated_at desc, created_at desc
on conflict (contact_id) do nothing;

-- ===== 0054_sales_alert_inbox.sql =====
-- /home/obed/Documents/Eny_consulting/Eny_consulting/supabase/migrations/0054_sales_alert_inbox.sql
insert into permissions (scope)
values ('sales:alerts:read'), ('sales:alerts:manage')
on conflict (scope) do nothing;

insert into role_permissions (role_id, permission_id)
select r.id, p.id
from roles r
cross join permissions p
where r.name in ('ceo', 'sales', 'sales_lead', 'enrollment', 'enrollment_lead')
  and p.scope in ('sales:alerts:read', 'sales:alerts:manage')
on conflict do nothing;

create table if not exists operational_alert_user_states (
  alert_id uuid not null references operational_alerts(id) on delete cascade,
  user_id uuid not null,
  read_at timestamptz,
  dismissed_at timestamptz,
  primary key (alert_id, user_id)
);

create index if not exists operational_alert_user_states_user_idx
  on operational_alert_user_states(user_id, dismissed_at, read_at);

alter table operational_alert_user_states enable row level security;
revoke all on operational_alert_user_states from public, anon, authenticated;
grant all on operational_alert_user_states to service_role;

-- ===== 0055_ghl_contact_sync_state.sql =====
-- /home/obed/Documents/Eny_consulting/Eny_consulting/supabase/migrations/0055_ghl_contact_sync_state.sql
create table if not exists ghl_contact_sync_state (
  id integer primary key check (id = 1),
  cursor_id text,
  cursor_after text,
  status text not null default 'idle',
  cycle_cutoff_at timestamptz,
  last_run_at timestamptz,
  last_success_at timestamptz,
  contacts_scanned integer not null default 0,
  contacts_queued integer not null default 0,
  updated_at timestamptz not null default now()
);

alter table ghl_contact_sync_state enable row level security;
revoke all on ghl_contact_sync_state from public, anon, authenticated;
grant all on ghl_contact_sync_state to service_role;

-- ===== 0056_shared_google_calendar_oauth.sql =====
-- /home/obed/Documents/Eny_consulting/Eny_consulting/supabase/migrations/0056_shared_google_calendar_oauth.sql
create table if not exists google_calendar_oauth_states (
  id uuid primary key default gen_random_uuid(),
  state_hash text not null unique,
  connected_by uuid not null references auth.users(id) on delete cascade,
  redirect_origin text not null,
  expires_at timestamptz not null,
  used_at timestamptz,
  created_at timestamptz not null default now()
);

create index if not exists google_calendar_oauth_states_expires_at_idx
  on google_calendar_oauth_states (expires_at);

create table if not exists google_calendar_connections (
  id uuid primary key default gen_random_uuid(),
  shared_slot smallint not null default 1 unique check (shared_slot = 1),
  connected_by uuid references auth.users(id) on delete set null,
  access_token_encrypted text not null,
  refresh_token_encrypted text not null,
  token_expires_at timestamptz not null,
  scopes text[] not null default '{}',
  status text not null default 'connected'
    check (status in ('connected', 'error')),
  connected_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

alter table google_calendar_oauth_states enable row level security;
alter table google_calendar_connections enable row level security;

insert into permissions (scope)
values ('calendar:read'), ('calendar:manage')
on conflict (scope) do nothing;

insert into role_permissions (role_id, permission_id)
select r.id, p.id
from roles r
cross join permissions p
where (r.name = 'ceo' and p.scope in ('calendar:read', 'calendar:manage'))
   or (r.name in ('executive_assistant', 'marketing', 'marketing_lead') and p.scope = 'calendar:read')
on conflict do nothing;

-- ===== 0057_shared_kajabi_connection.sql =====
/home/obed/Documents/Eny_consulting/Eny_consulting/supabase/migrations/0057_shared_kajabi_connection.sql
create table if not exists kajabi_connections (
  id uuid primary key default gen_random_uuid(),
  shared_slot smallint not null default 1 unique check (shared_slot = 1),
  client_id_encrypted text not null,
  client_secret_encrypted text not null,
  site_id_encrypted text not null,
  last_validated_at timestamptz not null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);


alter table kajabi_connections enable row level security;


insert into permissions (scope)
values ('integrations:kajabi:manage')
on conflict (scope) do nothing;


insert into role_permissions (role_id, permission_id)
select r.id, p.id
from roles r
cross join permissions p
where r.name = 'ceo'
  and p.scope = 'integrations:kajabi:manage'
on conflict do nothing;

-- ===== 0058_ghl_social_analytics.sql =====
-- /home/obed/Documents/Eny_consulting/Eny_consulting/supabase/migrations/0058_ghl_social_analytics.sql

alter table social_posts
  drop constraint if exists social_posts_platform_check;

alter table social_posts
  add constraint social_posts_platform_check
  check (platform in ('linkedin', 'instagram', 'facebook', 'x', 'tiktok', 'youtube', 'pinterest'));

create table if not exists social_accounts (
  id uuid primary key default gen_random_uuid(),
  ghl_location_id text not null,
  platform text not null check (platform in ('linkedin', 'instagram', 'facebook', 'x', 'tiktok', 'youtube', 'pinterest')),
  external_account_id text not null,
  display_name text not null,
  account_type text,
  active boolean not null default true,
  is_expired boolean not null default false,
  metadata_json jsonb not null default '{}'::jsonb,
  synced_at timestamptz not null,
  created_by uuid not null references auth.users(id) on delete restrict,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint social_accounts_external_identity_key
    unique (ghl_location_id, platform, external_account_id)
);

create index if not exists social_accounts_location_platform_idx
  on social_accounts(ghl_location_id, platform, active);

alter table social_accounts enable row level security;

create policy "Authenticated users can view social accounts"
  on social_accounts for select using (auth.uid() is not null);

-- ===== 0059_kajabi_to_ghl.sql =====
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

-- ===== 0059_social_analytics_sync_state.sql =====
-- /home/obed/Documents/Eny_consulting/Eny_consulting/supabase/migrations/0059_social_analytics_sync_state.sql

create table if not exists social_analytics_sync_state (
  ghl_location_id text primary key,
  last_attempted_at timestamptz not null,
  last_success_at timestamptz,
  last_error text,
  last_period_days integer,
  accounts_synced integer not null default 0,
  posts_processed integer not null default 0,
  metrics_recorded integer not null default 0,
  updated_by uuid not null references auth.users(id) on delete restrict,
  updated_at timestamptz not null default now()
);

alter table social_analytics_sync_state enable row level security;

create policy "Authenticated users can view social analytics sync state"
  on social_analytics_sync_state for select using (auth.uid() is not null);

-- ===== 0060_marketing_social_sync_permission.sql =====
-- /home/obed/Documents/Eny_consulting/Eny_consulting/supabase/migrations/0060_marketing_social_sync_permission.sql

insert into permissions (scope)
values ('marketing:social:sync')
on conflict (scope) do nothing;

insert into role_permissions (role_id, permission_id)
select r.id, p.id
from roles r
cross join permissions p
where r.name in ('ceo', 'marketing', 'marketing_lead')
  and p.scope = 'marketing:social:sync'
on conflict do nothing;

COMMIT;
-- RxIndex application database schema.
-- Run in the Supabase SQL Editor for the application project (not DrugIndex).
-- Access is limited to nursing staff and administrators because these tables contain health data.
-- Assign the role in auth.users.app_metadata (never user_metadata).

create table if not exists public.students (
  id uuid primary key default gen_random_uuid(),
  reg_no text not null unique,
  first_name text not null,
  last_name text not null,
  form_class text not null default '',
  known_allergies text[] not null default '{}',
  created_at timestamptz not null default now()
);

alter table public.students
  add column if not exists form_class text not null default '';

create table if not exists public.prescriptions (
  id uuid primary key default gen_random_uuid(),
  student_id uuid not null references public.students(id),
  drug_name text not null,
  ai_key text,
  dosage text not null,
  doses_remaining integer not null default 0 check (doses_remaining >= 0),
  next_dose_due timestamptz not null,
  status text not null default 'active',
  notes text,
  created_at timestamptz not null default now()
);

create table if not exists public.dispense_logs (
  id uuid primary key default gen_random_uuid(),
  student_id uuid not null references public.students(id),
  drug_name text not null,
  action text not null default 'Dispensed',
  notes text,
  created_at timestamptz not null default now()
);

create table if not exists public.inventory (
  id uuid primary key default gen_random_uuid(),
  drug_name text not null unique,
  total_stock numeric(12, 2) not null default 0 check (total_stock >= 0),
  reorder_level numeric(12, 2) not null default 50 check (reorder_level >= 0),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create index if not exists prescriptions_student_id_idx
  on public.prescriptions (student_id);
create index if not exists prescriptions_status_next_dose_due_idx
  on public.prescriptions (status, next_dose_due);
create index if not exists dispense_logs_created_at_idx
  on public.dispense_logs (created_at desc);
create index if not exists dispense_logs_student_id_idx
  on public.dispense_logs (student_id);

alter table public.students enable row level security;
alter table public.prescriptions enable row level security;
alter table public.dispense_logs enable row level security;
alter table public.inventory enable row level security;

do $$
declare
  existing_policy record;
begin
  for existing_policy in
    select policyname, tablename
    from pg_policies
    where schemaname = 'public'
      and tablename in ('students', 'prescriptions', 'dispense_logs', 'inventory')
  loop
    execute format('drop policy %I on public.%I', existing_policy.policyname, existing_policy.tablename);
  end loop;
end
$$;

drop policy if exists "Authenticated users can read students" on public.students;
drop policy if exists "Authenticated users can create students" on public.students;
drop policy if exists "Authorized staff can read students" on public.students;
create policy "Authorized staff can read students"
  on public.students for select to authenticated
  using ((auth.jwt() -> 'app_metadata' ->> 'role') in ('nurse', 'admin'));
drop policy if exists "Authorized staff can create students" on public.students;
create policy "Authorized staff can create students"
  on public.students for insert to authenticated
  with check ((auth.jwt() -> 'app_metadata' ->> 'role') in ('nurse', 'admin'));

drop policy if exists "Authenticated users can read prescriptions" on public.prescriptions;
drop policy if exists "Authenticated users can create prescriptions" on public.prescriptions;
drop policy if exists "Authenticated users can update prescriptions" on public.prescriptions;
drop policy if exists "Authorized staff can read prescriptions" on public.prescriptions;
create policy "Authorized staff can read prescriptions"
  on public.prescriptions for select to authenticated
  using ((auth.jwt() -> 'app_metadata' ->> 'role') in ('nurse', 'admin'));
drop policy if exists "Authorized staff can create prescriptions" on public.prescriptions;
create policy "Authorized staff can create prescriptions"
  on public.prescriptions for insert to authenticated
  with check ((auth.jwt() -> 'app_metadata' ->> 'role') in ('nurse', 'admin'));
drop policy if exists "Authorized staff can update prescriptions" on public.prescriptions;
create policy "Authorized staff can update prescriptions"
  on public.prescriptions for update to authenticated
  using ((auth.jwt() -> 'app_metadata' ->> 'role') in ('nurse', 'admin'))
  with check ((auth.jwt() -> 'app_metadata' ->> 'role') in ('nurse', 'admin'));

drop policy if exists "Authenticated users can read dispense logs" on public.dispense_logs;
drop policy if exists "Authenticated users can create dispense logs" on public.dispense_logs;
drop policy if exists "Authorized staff can read dispense logs" on public.dispense_logs;
create policy "Authorized staff can read dispense logs"
  on public.dispense_logs for select to authenticated
  using ((auth.jwt() -> 'app_metadata' ->> 'role') in ('nurse', 'admin'));
drop policy if exists "Authorized staff can create dispense logs" on public.dispense_logs;
create policy "Authorized staff can create dispense logs"
  on public.dispense_logs for insert to authenticated
  with check ((auth.jwt() -> 'app_metadata' ->> 'role') in ('nurse', 'admin'));

drop policy if exists "Authenticated users can read inventory" on public.inventory;
drop policy if exists "Authenticated users can create inventory" on public.inventory;
drop policy if exists "Authenticated users can update inventory" on public.inventory;
drop policy if exists "Authorized staff can read inventory" on public.inventory;
create policy "Authorized staff can read inventory"
  on public.inventory for select to authenticated
  using ((auth.jwt() -> 'app_metadata' ->> 'role') in ('nurse', 'admin'));
drop policy if exists "Authorized staff can create inventory" on public.inventory;
create policy "Authorized staff can create inventory"
  on public.inventory for insert to authenticated
  with check ((auth.jwt() -> 'app_metadata' ->> 'role') in ('nurse', 'admin'));
drop policy if exists "Authorized staff can update inventory" on public.inventory;
create policy "Authorized staff can update inventory"
  on public.inventory for update to authenticated
  using ((auth.jwt() -> 'app_metadata' ->> 'role') in ('nurse', 'admin'))
  with check ((auth.jwt() -> 'app_metadata' ->> 'role') in ('nurse', 'admin'));

grant select, insert on public.students to authenticated;
grant select, insert, update on public.prescriptions to authenticated;
grant select, insert on public.dispense_logs to authenticated;
grant select, insert, update on public.inventory to authenticated;
grant usage on schema public to authenticated;
-- =====================================================================
-- RecKip — initial schema
-- Profiles (people) → Records (documents/items) → Attachments (files)
-- Access: owner + explicit shares (viewer / editor), enforced by RLS.
-- =====================================================================

create extension if not exists pgcrypto;

-- ---------- Types ----------------------------------------------------
do $$ begin
  create type public.share_role as enum ('viewer', 'editor');
exception when duplicate_object then null; end $$;

-- ---------- Common updated_at trigger --------------------------------
create or replace function public.set_updated_at()
returns trigger language plpgsql as $$
begin
  new.updated_at = now();
  return new;
end $$;

-- ---------- Profiles (a person whose records we keep) ----------------
create table if not exists public.profiles (
  id             uuid primary key default gen_random_uuid(),
  owner_id       uuid not null default auth.uid() references auth.users(id) on delete cascade,
  full_name      text not null check (length(trim(full_name)) > 0),
  relationship   text,                -- Self, Spouse, Child, Parent, ...
  date_of_birth  date,
  gender         text,
  blood_group    text,
  avatar_path    text,                -- path inside the 'vault' bucket
  emergency_contact text,
  notes          text,
  created_at     timestamptz not null default now(),
  updated_at     timestamptz not null default now()
);
create index if not exists profiles_owner_idx on public.profiles(owner_id);
create trigger profiles_updated_at before update on public.profiles
  for each row execute function public.set_updated_at();

-- ---------- Sharing --------------------------------------------------
create table if not exists public.profile_shares (
  profile_id  uuid not null references public.profiles(id) on delete cascade,
  user_id     uuid not null references auth.users(id) on delete cascade,
  role        public.share_role not null default 'viewer',
  invited_by  uuid not null default auth.uid() references auth.users(id),
  created_at  timestamptz not null default now(),
  primary key (profile_id, user_id)
);
create index if not exists profile_shares_user_idx on public.profile_shares(user_id);

-- ---------- Access helpers (security definer to avoid RLS recursion) --
create or replace function public.can_view_profile(p_profile_id uuid)
returns boolean language sql stable security definer set search_path = public as $$
  select exists (select 1 from profiles p where p.id = p_profile_id and p.owner_id = auth.uid())
      or exists (select 1 from profile_shares s where s.profile_id = p_profile_id and s.user_id = auth.uid());
$$;

create or replace function public.can_edit_profile(p_profile_id uuid)
returns boolean language sql stable security definer set search_path = public as $$
  select exists (select 1 from profiles p where p.id = p_profile_id and p.owner_id = auth.uid())
      or exists (select 1 from profile_shares s
                 where s.profile_id = p_profile_id and s.user_id = auth.uid() and s.role = 'editor');
$$;

create or replace function public.is_profile_owner(p_profile_id uuid)
returns boolean language sql stable security definer set search_path = public as $$
  select exists (select 1 from profiles p where p.id = p_profile_id and p.owner_id = auth.uid());
$$;

-- ---------- Categories (system + user-defined) -----------------------
-- field_schema: [{ "key": "number", "label": "Number", "type": "secret",
--                  "options": [...]? , "required": bool? }]
-- types: text | multiline | number | date | select | secret | phone
create table if not exists public.categories (
  id            uuid primary key default gen_random_uuid(),
  owner_id      uuid references auth.users(id) on delete cascade, -- null = system category
  key           text not null,
  name          text not null,
  icon          text not null default 'folder',
  color         text not null default '#534AB7',
  field_schema  jsonb not null default '[]'::jsonb,
  sort_order    int not null default 100,
  created_at    timestamptz not null default now()
);
create unique index if not exists categories_key_owner_uq
  on public.categories (key, coalesce(owner_id, '00000000-0000-0000-0000-000000000000'::uuid));

-- ---------- Records --------------------------------------------------
create table if not exists public.records (
  id            uuid primary key default gen_random_uuid(),
  profile_id    uuid not null references public.profiles(id) on delete cascade,
  category_id   uuid not null references public.categories(id),
  title         text not null check (length(trim(title)) > 0),
  fields        jsonb not null default '{}'::jsonb,
  tags          text[] not null default '{}',
  issue_date    date,
  expiry_date   date,
  remind_days   int[] not null default '{30,7,1}',
  is_sensitive  boolean not null default false,
  notes         text,
  created_by    uuid not null default auth.uid() references auth.users(id),
  created_at    timestamptz not null default now(),
  updated_at    timestamptz not null default now()
);
create index if not exists records_profile_idx  on public.records(profile_id);
create index if not exists records_category_idx on public.records(category_id);
create index if not exists records_expiry_idx   on public.records(expiry_date) where expiry_date is not null;
create index if not exists records_search_idx   on public.records
  using gin (to_tsvector('simple', coalesce(title,'') || ' ' || coalesce(notes,'')));
create trigger records_updated_at before update on public.records
  for each row execute function public.set_updated_at();

-- ---------- Attachments ----------------------------------------------
create table if not exists public.attachments (
  id            uuid primary key default gen_random_uuid(),
  record_id     uuid not null references public.records(id) on delete cascade,
  profile_id    uuid not null references public.profiles(id) on delete cascade,
  storage_path  text not null unique,   -- {profile_id}/{record_id}/{uuid}-{file_name}
  file_name     text not null,
  mime_type     text,
  size_bytes    bigint,
  created_by    uuid not null default auth.uid() references auth.users(id),
  created_at    timestamptz not null default now()
);
create index if not exists attachments_record_idx on public.attachments(record_id);

-- keep attachments.profile_id consistent with its record
create or replace function public.attachments_set_profile()
returns trigger language plpgsql as $$
begin
  select r.profile_id into new.profile_id from public.records r where r.id = new.record_id;
  return new;
end $$;
create trigger attachments_profile_sync before insert or update on public.attachments
  for each row execute function public.attachments_set_profile();

-- ---------- Reminders ------------------------------------------------
create table if not exists public.reminders (
  id           uuid primary key default gen_random_uuid(),
  record_id    uuid not null references public.records(id) on delete cascade,
  profile_id   uuid not null references public.profiles(id) on delete cascade,
  user_id      uuid not null references auth.users(id) on delete cascade,
  due_on       date not null,           -- the expiry date
  days_before  int not null,
  status       text not null default 'pending' check (status in ('pending','sent','dismissed')),
  sent_at      timestamptz,
  created_at   timestamptz not null default now(),
  unique (record_id, user_id, due_on, days_before)
);
create index if not exists reminders_pending_idx on public.reminders(status) where status = 'pending';

-- Generate today's reminders for owners and editors. Run daily (pg_cron below).
create or replace function public.generate_due_reminders()
returns int language plpgsql security definer set search_path = public as $$
declare n int;
begin
  insert into reminders (record_id, profile_id, user_id, due_on, days_before)
  select r.id, r.profile_id, u.user_id, r.expiry_date, d
  from records r
  cross join lateral unnest(r.remind_days) as t(d)
  cross join lateral (
    select p.owner_id as user_id from profiles p where p.id = r.profile_id
    union
    select s.user_id from profile_shares s where s.profile_id = r.profile_id and s.role = 'editor'
  ) u
  where r.expiry_date is not null
    and r.expiry_date - d = current_date
  on conflict do nothing;
  get diagnostics n = row_count;
  return n;
end $$;

-- ---------- Expiring view (RLS applies via security_invoker) ---------
create or replace view public.expiring_records with (security_invoker = true) as
select r.*, p.full_name as profile_name, c.name as category_name, c.icon as category_icon,
       c.color as category_color, (r.expiry_date - current_date) as days_left
from public.records r
join public.profiles p   on p.id = r.profile_id
join public.categories c on c.id = r.category_id
where r.expiry_date is not null
  and r.expiry_date <= current_date + 90;

-- ---------- Share by email (owner only) ------------------------------
create or replace function public.share_profile(p_profile_id uuid, p_email text, p_role public.share_role default 'viewer')
returns void language plpgsql security definer set search_path = public, auth as $$
declare v_user uuid;
begin
  if not public.is_profile_owner(p_profile_id) then
    raise exception 'Only the profile owner can share it';
  end if;
  select id into v_user from auth.users where lower(email) = lower(trim(p_email));
  if v_user is null then
    raise exception 'No RecKip account uses %', p_email;
  end if;
  if v_user = auth.uid() then
    raise exception 'You already own this profile';
  end if;
  insert into public.profile_shares (profile_id, user_id, role)
  values (p_profile_id, v_user, p_role)
  on conflict (profile_id, user_id) do update set role = excluded.role;
end $$;

-- List who a profile is shared with (owner only), including emails
create or replace function public.profile_share_list(p_profile_id uuid)
returns table (user_id uuid, email text, role public.share_role, created_at timestamptz)
language sql stable security definer set search_path = public, auth as $$
  select s.user_id, u.email::text, s.role, s.created_at
  from public.profile_shares s join auth.users u on u.id = s.user_id
  where s.profile_id = p_profile_id and public.is_profile_owner(p_profile_id)
  order by s.created_at;
$$;

-- =====================================================================
-- Row-level security
-- =====================================================================
alter table public.profiles       enable row level security;
alter table public.profile_shares enable row level security;
alter table public.categories     enable row level security;
alter table public.records        enable row level security;
alter table public.attachments    enable row level security;
alter table public.reminders      enable row level security;

-- profiles
create policy profiles_select on public.profiles for select using (public.can_view_profile(id));
create policy profiles_insert on public.profiles for insert with check (owner_id = auth.uid());
create policy profiles_update on public.profiles for update using (public.can_edit_profile(id))
  with check (public.can_edit_profile(id));
create policy profiles_delete on public.profiles for delete using (owner_id = auth.uid());

-- shares
create policy shares_select on public.profile_shares for select
  using (user_id = auth.uid() or public.is_profile_owner(profile_id));
create policy shares_insert on public.profile_shares for insert
  with check (public.is_profile_owner(profile_id));
create policy shares_update on public.profile_shares for update
  using (public.is_profile_owner(profile_id));
create policy shares_delete on public.profile_shares for delete
  using (public.is_profile_owner(profile_id) or user_id = auth.uid());

-- categories
create policy categories_select on public.categories for select
  using (owner_id is null or owner_id = auth.uid());
create policy categories_insert on public.categories for insert with check (owner_id = auth.uid());
create policy categories_update on public.categories for update using (owner_id = auth.uid());
create policy categories_delete on public.categories for delete using (owner_id = auth.uid());

-- records
create policy records_select on public.records for select using (public.can_view_profile(profile_id));
create policy records_insert on public.records for insert with check (public.can_edit_profile(profile_id));
create policy records_update on public.records for update using (public.can_edit_profile(profile_id))
  with check (public.can_edit_profile(profile_id));
create policy records_delete on public.records for delete using (public.can_edit_profile(profile_id));

-- attachments
create policy attachments_select on public.attachments for select using (public.can_view_profile(profile_id));
create policy attachments_insert on public.attachments for insert
  with check (public.can_edit_profile((select r.profile_id from public.records r where r.id = record_id)));
create policy attachments_delete on public.attachments for delete using (public.can_edit_profile(profile_id));

-- reminders
create policy reminders_select on public.reminders for select using (user_id = auth.uid());
create policy reminders_update on public.reminders for update using (user_id = auth.uid());

-- =====================================================================
-- Storage: private 'vault' bucket. Path starts with the profile id.
-- =====================================================================
insert into storage.buckets (id, name, public, file_size_limit)
values ('vault', 'vault', false, 52428800)   -- 50 MB per file
on conflict (id) do nothing;

create policy vault_select on storage.objects for select to authenticated
  using (bucket_id = 'vault' and public.can_view_profile(((storage.foldername(name))[1])::uuid));
create policy vault_insert on storage.objects for insert to authenticated
  with check (bucket_id = 'vault' and public.can_edit_profile(((storage.foldername(name))[1])::uuid));
create policy vault_update on storage.objects for update to authenticated
  using (bucket_id = 'vault' and public.can_edit_profile(((storage.foldername(name))[1])::uuid));
create policy vault_delete on storage.objects for delete to authenticated
  using (bucket_id = 'vault' and public.can_edit_profile(((storage.foldername(name))[1])::uuid));

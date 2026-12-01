-- =====================================================================
-- RecKip — Notes (free-form, optionally linked to a person or record)
-- and note reminders.
-- =====================================================================

create table if not exists public.notes (
  id          uuid primary key default gen_random_uuid(),
  owner_id    uuid not null default auth.uid() references auth.users(id) on delete cascade,
  profile_id  uuid references public.profiles(id) on delete cascade,  -- optional: about a person
  record_id   uuid references public.records(id) on delete cascade,   -- optional: about a record
  title       text not null default '',
  body        text not null default '',
  color       text,                                                   -- '#RRGGBB' or null
  is_pinned   boolean not null default false,
  tags        text[] not null default '{}',
  remind_at   timestamptz,                                            -- optional reminder
  is_done     boolean not null default false,                         -- reminder handled
  created_at  timestamptz not null default now(),
  updated_at  timestamptz not null default now(),
  check (length(trim(title)) > 0 or length(trim(body)) > 0)
);
create index if not exists notes_owner_idx   on public.notes(owner_id);
create index if not exists notes_profile_idx on public.notes(profile_id);
create index if not exists notes_remind_idx  on public.notes(remind_at) where remind_at is not null and not is_done;
create trigger notes_updated_at before update on public.notes
  for each row execute function public.set_updated_at();

-- A note on a record always belongs to that record's person.
create or replace function public.notes_sync_profile()
returns trigger language plpgsql as $$
begin
  if new.record_id is not null then
    select r.profile_id into new.profile_id from public.records r where r.id = new.record_id;
  end if;
  return new;
end $$;
create trigger notes_profile_sync before insert or update on public.notes
  for each row execute function public.notes_sync_profile();

alter table public.notes enable row level security;

-- Personal notes: owner only. Notes on a person: anyone who can see / edit that person.
create policy notes_select on public.notes for select
  using (owner_id = auth.uid() or (profile_id is not null and public.can_view_profile(profile_id)));
create policy notes_insert on public.notes for insert
  with check (owner_id = auth.uid() and (profile_id is null or public.can_edit_profile(profile_id)));
create policy notes_update on public.notes for update
  using (owner_id = auth.uid() or (profile_id is not null and public.can_edit_profile(profile_id)))
  with check ((profile_id is null and owner_id = auth.uid())
           or (profile_id is not null and public.can_edit_profile(profile_id)));
create policy notes_delete on public.notes for delete
  using (owner_id = auth.uid() or (profile_id is not null and public.can_edit_profile(profile_id)));

-- ---------- Reminders now cover notes too ----------------------------
alter table public.reminders alter column record_id drop not null;
alter table public.reminders alter column profile_id drop not null;
alter table public.reminders add column if not exists note_id uuid references public.notes(id) on delete cascade;
alter table public.reminders add column if not exists remind_at timestamptz;
alter table public.reminders drop constraint if exists reminders_target_chk;
alter table public.reminders add constraint reminders_target_chk check (record_id is not null or note_id is not null);
create unique index if not exists reminders_note_uq on public.reminders (note_id, user_id, remind_at) where note_id is not null;

-- Records: N days before expiry (once per day). Notes: as soon as remind_at passes.
-- Safe to run often; schedule every 15 minutes.
create or replace function public.generate_due_reminders()
returns int language plpgsql security definer set search_path = public as $$
declare n int; m int;
begin
  insert into reminders (record_id, profile_id, user_id, due_on, days_before)
  select r.id, r.profile_id, u.user_id, r.expiry_date, t.d
  from records r
  cross join lateral unnest(r.remind_days) as t(d)
  cross join lateral (
    select p.owner_id as user_id from profiles p where p.id = r.profile_id
    union
    select s.user_id from profile_shares s where s.profile_id = r.profile_id and s.role = 'editor'
  ) u
  where r.expiry_date is not null
    and r.expiry_date - t.d = current_date
  on conflict do nothing;
  get diagnostics n = row_count;

  insert into reminders (note_id, profile_id, user_id, due_on, days_before, remind_at)
  select nt.id, nt.profile_id, nt.owner_id, nt.remind_at::date, 0, nt.remind_at
  from notes nt
  where nt.remind_at is not null
    and not nt.is_done
    and nt.remind_at <= now()
    and nt.remind_at > now() - interval '2 days'
  on conflict do nothing;
  get diagnostics m = row_count;
  return n + m;
end $$;

-- Users can see reminders for their notes too (policy already filters by user_id).

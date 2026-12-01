-- =====================================================================
-- RecKip — Business cards (one person can have several, e.g. work + personal)
-- Shareable as QR/vCard/image, and as Apple Wallet / Google Wallet passes.
-- =====================================================================

create table if not exists public.business_cards (
  id            uuid primary key default gen_random_uuid(),
  profile_id    uuid not null references public.profiles(id) on delete cascade,
  label         text not null default 'Work',          -- "Work", "Personal"...
  full_name     text not null check (length(trim(full_name)) > 0),
  job_title     text,
  company       text,
  department    text,
  phone         text,
  mobile        text,
  email         text,
  website       text,
  address       text,
  linkedin      text,
  tagline       text,
  theme_color   text not null default '#1F2A44',       -- card background
  text_color    text not null default '#FFFFFF',
  logo_path     text,                                   -- image in the 'vault' bucket
  is_default    boolean not null default false,
  -- Wallet bookkeeping
  pass_serial   uuid not null default gen_random_uuid(),-- Apple serialNumber / Google object id
  created_by    uuid not null default auth.uid() references auth.users(id),
  created_at    timestamptz not null default now(),
  updated_at    timestamptz not null default now()
);
create index if not exists business_cards_profile_idx on public.business_cards(profile_id);
create trigger business_cards_updated_at before update on public.business_cards
  for each row execute function public.set_updated_at();

alter table public.business_cards enable row level security;

create policy cards_select on public.business_cards for select using (public.can_view_profile(profile_id));
create policy cards_insert on public.business_cards for insert with check (public.can_edit_profile(profile_id));
create policy cards_update on public.business_cards for update using (public.can_edit_profile(profile_id))
  with check (public.can_edit_profile(profile_id));
create policy cards_delete on public.business_cards for delete using (public.can_edit_profile(profile_id));

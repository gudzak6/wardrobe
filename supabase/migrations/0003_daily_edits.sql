-- Daily Edit storage and the clothing details the morning job reads.
-- Images stay where they already are. This migration does not add image storage.

alter table public.profiles
    add column if not exists timezone text not null default 'UTC',
    add column if not exists last_active_at timestamptz,
    add column if not exists styling_context jsonb;

alter table public.clothing_items
    add column if not exists texture text,
    add column if not exists silhouette text,
    add column if not exists layering_role text,
    add column if not exists compatible_colors text[] not null default '{}';

create table if not exists public.daily_edits (
    id uuid primary key default gen_random_uuid(),
    user_id uuid not null references auth.users (id) on delete cascade,
    day date not null,
    occasion text not null,
    source text not null check (source in ('gemini', 'local', 'mixed')),
    model text,
    outfits jsonb not null,
    weather jsonb,
    weather_is_live boolean not null default false,
    wardrobe_version text,
    ai_attempts integer not null default 0,
    input_tokens integer,
    output_tokens integer,
    estimated_cost_usd numeric,
    error text,
    generated_at timestamptz not null default now(),
    unique (user_id, day, occasion)
);

create index if not exists daily_edits_user_day_idx on public.daily_edits (user_id, day desc);

alter table public.daily_edits enable row level security;

drop policy if exists daily_edits_own on public.daily_edits;
create policy daily_edits_own on public.daily_edits
    for all using (user_id = auth.uid()) with check (user_id = auth.uid());

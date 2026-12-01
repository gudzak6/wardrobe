-- Shared cache of public product pages. No user wardrobe data is stored here.
-- The edge function still works when this table has not been applied yet.

create table public.product_extractions (
    url_key text primary key,
    payload jsonb not null,
    updated_at timestamptz not null default now()
);

alter table public.product_extractions enable row level security;

create policy "Authenticated users can read product extractions"
    on public.product_extractions
    for select
    to authenticated
    using (true);

create policy "Authenticated users can cache product extractions"
    on public.product_extractions
    for insert
    to authenticated
    with check (true);

create policy "Authenticated users can refresh product extractions"
    on public.product_extractions
    for update
    to authenticated
    using (true)
    with check (true);

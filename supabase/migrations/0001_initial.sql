-- Rotation wardrobe schema.
-- Apply with the Supabase CLI when cloud persistence is added.
-- The iOS app must use the publishable anon key and the signed-in user's JWT.
-- Do not ship the service-role key, and do not call Gemini from the device.

create table public.profiles (
    id uuid primary key references auth.users (id) on delete cascade,
    display_name text not null default '',
    aesthetics text[] not null default '{}',
    preferred_colors text[] not null default '{}',
    preferred_occasions text[] not null default '{}',
    created_at timestamptz not null default now(),
    updated_at timestamptz not null default now()
);

create table public.clothing_items (
    id uuid primary key,
    user_id uuid not null references auth.users (id) on delete cascade,
    name text not null,
    category text not null check (category in ('tops', 'bottoms', 'outerwear', 'shoes', 'accessories')),
    subcategory text,
    brand text,
    primary_color text,
    secondary_colors text[] not null default '{}',
    pattern text,
    material text,
    fit text,
    style_tags text[] not null default '{}',
    formality text,
    seasons text[] not null default '{}',
    warmth text,
    description text,
    original_image_path text,
    display_image_path text,
    purchase_price numeric,
    purchase_date date,
    status text not null default 'active' check (status in ('active', 'archived', 'pending', 'returned')),
    created_at timestamptz not null default now(),
    updated_at timestamptz not null default now()
);

create index clothing_items_user_idx on public.clothing_items (user_id, status, created_at desc);
create index clothing_items_category_idx on public.clothing_items (user_id, category);

create table public.outfits (
    id uuid primary key,
    user_id uuid not null references auth.users (id) on delete cascade,
    name text not null,
    occasion text not null,
    style text not null default '',
    explanation text not null default '',
    layering text,
    adjustments text,
    is_favorite boolean not null default false,
    created_at timestamptz not null default now(),
    updated_at timestamptz not null default now()
);

create index outfits_user_idx on public.outfits (user_id, created_at desc);

create table public.outfit_items (
    id uuid primary key,
    outfit_id uuid not null references public.outfits (id) on delete cascade,
    clothing_item_id uuid references public.clothing_items (id) on delete set null,
    item_name_snapshot text not null default '',
    clothing_role text not null check (clothing_role in ('outerwear', 'top', 'bottom', 'footwear', 'accessory')),
    display_order integer not null default 0,
    is_locked boolean not null default false
);

create index outfit_items_outfit_idx on public.outfit_items (outfit_id, display_order);

create table public.purchases (
    id uuid primary key,
    user_id uuid not null references auth.users (id) on delete cascade,
    clothing_item_id uuid references public.clothing_items (id) on delete set null,
    product_name text not null,
    brand text,
    retailer text,
    product_url text,
    purchase_price numeric,
    purchase_date date,
    status text not null check (status in ('ordered', 'received', 'returned')),
    image_path text,
    created_at timestamptz not null default now(),
    updated_at timestamptz not null default now()
);

create index purchases_user_idx on public.purchases (user_id, status);

create table public.wear_history (
    id uuid primary key,
    user_id uuid not null references auth.users (id) on delete cascade,
    outfit_id uuid not null references public.outfits (id) on delete cascade,
    worn_on date not null default current_date
);

create index wear_history_user_idx on public.wear_history (user_id, worn_on desc);

create table public.outfit_feedback (
    id uuid primary key,
    user_id uuid not null references auth.users (id) on delete cascade,
    outfit_id uuid not null references public.outfits (id) on delete cascade,
    feedback_type text not null,
    feedback_reason text,
    created_at timestamptz not null default now()
);

create index outfit_feedback_user_idx on public.outfit_feedback (user_id, created_at desc);

alter table public.profiles enable row level security;
alter table public.clothing_items enable row level security;
alter table public.outfits enable row level security;
alter table public.outfit_items enable row level security;
alter table public.purchases enable row level security;
alter table public.wear_history enable row level security;
alter table public.outfit_feedback enable row level security;

create policy profiles_own on public.profiles
    for all using (id = auth.uid()) with check (id = auth.uid());

create policy clothing_own on public.clothing_items
    for all using (user_id = auth.uid()) with check (user_id = auth.uid());

create policy outfits_own on public.outfits
    for all using (user_id = auth.uid()) with check (user_id = auth.uid());

create policy purchases_own on public.purchases
    for all using (user_id = auth.uid()) with check (user_id = auth.uid());

create policy wear_own on public.wear_history
    for all using (user_id = auth.uid()) with check (user_id = auth.uid());

create policy feedback_own on public.outfit_feedback
    for all using (user_id = auth.uid()) with check (user_id = auth.uid());

create policy outfit_items_own on public.outfit_items
    for all using (
        exists (
            select 1 from public.outfits
            where outfits.id = outfit_items.outfit_id and outfits.user_id = auth.uid()
        )
        and (
            clothing_item_id is null
            or exists (
                select 1 from public.clothing_items
                where clothing_items.id = outfit_items.clothing_item_id
                  and clothing_items.user_id = auth.uid()
            )
        )
    )
    with check (
        exists (
            select 1 from public.outfits
            where outfits.id = outfit_items.outfit_id and outfits.user_id = auth.uid()
        )
        and (
            clothing_item_id is null
            or exists (
                select 1 from public.clothing_items
                where clothing_items.id = outfit_items.clothing_item_id
                  and clothing_items.user_id = auth.uid()
            )
        )
    );

insert into storage.buckets (id, name, public)
values ('clothing', 'clothing', false)
on conflict (id) do nothing;

create policy clothing_storage_read on storage.objects
    for select to authenticated
    using (
        bucket_id = 'clothing'
        and (storage.foldername(name))[1] = auth.uid()::text
    );

create policy clothing_storage_write on storage.objects
    for insert to authenticated
    with check (
        bucket_id = 'clothing'
        and (storage.foldername(name))[1] = auth.uid()::text
    );

create policy clothing_storage_update on storage.objects
    for update to authenticated
    using (
        bucket_id = 'clothing'
        and (storage.foldername(name))[1] = auth.uid()::text
    );

create policy clothing_storage_delete on storage.objects
    for delete to authenticated
    using (
        bucket_id = 'clothing'
        and (storage.foldername(name))[1] = auth.uid()::text
    );

-- Migration 035: variants under one website_products row (migration 031) —
-- e.g. "Red / Large" vs "Blue / Small" for the same product, each with its
-- own optional price/sale price. A product with no variants behaves
-- exactly as before; the public detail page only shows a variant picker
-- when at least one exists.
--
-- Run in Supabase Dashboard -> SQL Editor, after 034_website_products_price_images.sql.

begin;

create table public.website_product_variants (
  id          uuid primary key default gen_random_uuid(),
  company_id  uuid not null references public.companies(id) on delete cascade,
  product_id  uuid not null references public.website_products(id) on delete cascade,
  name        text not null,
  price       numeric(14,2),
  sale_price  numeric(14,2),
  sort_order  int not null default 0,
  created_by  uuid not null references public.users(id) on delete restrict,
  updated_by  uuid references public.users(id) on delete set null,
  created_at  timestamptz not null default now(),
  updated_at  timestamptz not null default now()
);

create index website_product_variants_product_idx on public.website_product_variants(product_id, sort_order);
create index website_product_variants_company_idx on public.website_product_variants(company_id);

alter table public.website_product_variants enable row level security;

create trigger trg_website_product_variants_updated_at before update on public.website_product_variants
  for each row execute function public.set_updated_at();

-- Locked down like website_products itself — all access goes through the
-- backend's service-role key, never PostgREST directly from the browser.
revoke all on public.website_product_variants from anon, authenticated;

commit;

-- Migration 031: website showcase products — the image/title/description/
-- category cards shown on the public marketing site's home page and
-- Products page, editable from the dashboard (Website section). Images
-- themselves live in the Supabase Storage "dump" bucket (assumed public);
-- this table just stores the resulting public URL.
--
-- The public site has no login/tenant concept of its own — it's one
-- bespoke marketing site, not a per-company storefront — so the public
-- read endpoint ignores company_id and returns every active row from
-- every company. company_id is kept purely so the dashboard's normal
-- per-company auth (require_manager/require_member) still applies to
-- who's allowed to add/edit/delete.
--
-- Run in Supabase Dashboard -> SQL Editor, after 030_next_purchase_after.sql.

begin;

create table public.website_products (
  id          uuid primary key default gen_random_uuid(),
  company_id  uuid not null references public.companies(id) on delete cascade,
  title       text not null,
  description text,
  category    text,
  image_url   text,
  is_active   boolean not null default true,
  sort_order  int not null default 0,
  created_by  uuid not null references public.users(id) on delete restrict,
  updated_by  uuid references public.users(id) on delete set null,
  created_at  timestamptz not null default now(),
  updated_at  timestamptz not null default now()
);

create index website_products_company_idx on public.website_products(company_id);
create index website_products_active_idx on public.website_products(is_active, sort_order);

alter table public.website_products enable row level security;

create trigger trg_website_products_updated_at before update on public.website_products
  for each row execute function public.set_updated_at();

-- Locked down like every other table here — all access goes through the
-- backend's service-role key, never PostgREST directly from the browser.
revoke all on public.website_products from anon, authenticated;

commit;

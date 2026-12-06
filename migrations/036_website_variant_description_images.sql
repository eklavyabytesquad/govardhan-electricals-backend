-- Migration 036: each variant (migration 035) gets its own description and
-- image gallery, not just a name and price — so "Red / Large" can show a
-- different photo and blurb than "Blue / Small" under the same product.
-- The public detail page falls back to the parent product's own
-- description/images whenever the selected variant doesn't have its own.
--
-- Run in Supabase Dashboard -> SQL Editor, after 035_website_product_variants.sql.

begin;

alter table public.website_product_variants
  add column if not exists description text,
  add column if not exists image_urls jsonb not null default '[]'::jsonb;

commit;

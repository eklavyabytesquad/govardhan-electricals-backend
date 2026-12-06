-- Migration 034: adds price/sale_price and a multi-image gallery to
-- website_products (migration 031) — the public site's product detail
-- page can now show more than one photo (zoomable) plus a price, with an
-- optional strikethrough sale price. image_urls is the full gallery;
-- image_url stays as the first image for the existing thumbnail/card
-- code (dashboard table, home page, Products page) and is kept in sync
-- by the service layer whenever image_urls changes.
--
-- Run in Supabase Dashboard -> SQL Editor, after 031_website_products.sql.

begin;

alter table public.website_products
  add column if not exists price numeric(14,2),
  add column if not exists sale_price numeric(14,2),
  add column if not exists image_urls jsonb not null default '[]'::jsonb;

update public.website_products
   set image_urls = jsonb_build_array(image_url)
 where image_url is not null and image_urls = '[]'::jsonb;

commit;

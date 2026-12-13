-- Migration 041: a short label for the base product itself, shown in the
-- variant strip/chip instead of the generic "Main" whenever the product
-- has variants — e.g. product "Wall Bulb" with variant_label
-- "Wall Bulb 1+1", alongside variants "Wall Bulb 2+2", "Wall Bulb 3+3".
-- Optional — products with nothing set here keep showing "Main".
--
-- Run in Supabase Dashboard -> SQL Editor, after 040_item_history.sql.

begin;

alter table public.website_products
  add column if not exists variant_label text;

commit;

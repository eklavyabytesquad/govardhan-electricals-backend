-- Migration 028: per-item "what did we last sell/buy this for" — used to
-- auto-fill a line's Rate with the actual last transaction price instead
-- of the item master's static default_sale_rate/default_purchase_rate,
-- and to show the last purchase (cost) rate as a reference while pricing
-- a sale.
--
-- Run in Supabase Dashboard -> SQL Editor, after 027_ledger_aadhar_and_delete.sql.

begin;

create or replace view public.v_item_last_rates as
select
  i.company_id,
  i.id as item_id,
  ls.rate as last_sale_rate,
  ls.date as last_sale_date,
  lp.rate as last_purchase_rate,
  lp.date as last_purchase_date
from public.items i
left join lateral (
  select vi.rate, v.date
  from public.voucher_items vi
  join public.vouchers v on v.company_id = vi.company_id and v.id = vi.voucher_id
  join public.voucher_types vt on vt.company_id = v.company_id and vt.id = v.voucher_type_id
  where vi.company_id = i.company_id and vi.item_id = i.id
    and v.status = 'active' and vt.code = 'sales'
  order by v.date desc, v.created_at desc
  limit 1
) ls on true
left join lateral (
  select vi.rate, v.date
  from public.voucher_items vi
  join public.vouchers v on v.company_id = vi.company_id and v.id = vi.voucher_id
  join public.voucher_types vt on vt.company_id = v.company_id and vt.id = v.voucher_type_id
  where vi.company_id = i.company_id and vi.item_id = i.id
    and v.status = 'active' and vt.code = 'purchase'
  order by v.date desc, v.created_at desc
  limit 1
) lp on true;

revoke all on public.v_item_last_rates from anon, authenticated;

commit;

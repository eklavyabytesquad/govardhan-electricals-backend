-- Migration 029: stock balance AS OF an arbitrary date — lets the frontend
-- warn "you're selling this before it was ever purchased" when a sale is
-- backdated earlier than the item's purchases, instead of silently letting
-- it through (the existing insufficient-stock check only looks at TODAY's
-- total stock, which doesn't catch a backdated sale when later purchases
-- have since topped the item back up).
--
-- Run in Supabase Dashboard -> SQL Editor, after 028_item_last_rates.sql.

begin;

create or replace function public.report_stock_balance_as_of(p_company_id uuid, p_as_of date)
returns table(item_id uuid, balance_qty numeric)
language sql
stable
as $$
  select vi.item_id, sum(vi.qty_in) - sum(vi.qty_out) as balance_qty
  from public.voucher_items vi
  join public.vouchers v on v.company_id = vi.company_id and v.id = vi.voucher_id
  join public.voucher_types vt on vt.company_id = v.company_id and vt.id = v.voucher_type_id
  where vi.company_id = p_company_id and v.status = 'active' and vt.stock_effect <> 'none'
    and v.date <= p_as_of
  group by vi.item_id;
$$;

revoke execute on function public.report_stock_balance_as_of(uuid, date) from public, anon, authenticated;

commit;

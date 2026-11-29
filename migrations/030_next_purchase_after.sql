-- Migration 030: for each item, the earliest active purchase dated AFTER
-- a given date — lets the backdated-sale warning (migration 029's
-- stock-balance-as-of check) name exactly which purchase bill is why
-- today's stock looks fine even though the sale's own date doesn't add up.
--
-- Run in Supabase Dashboard -> SQL Editor, after 029_stock_balance_as_of.sql.

begin;

create or replace function public.report_next_purchase_after(p_company_id uuid, p_as_of date)
returns table(item_id uuid, voucher_no text, purchase_date date)
language sql
stable
as $$
  select distinct on (vi.item_id)
    vi.item_id, v.voucher_no, v.date as purchase_date
  from public.voucher_items vi
  join public.vouchers v on v.company_id = vi.company_id and v.id = vi.voucher_id
  join public.voucher_types vt on vt.company_id = v.company_id and vt.id = v.voucher_type_id
  where vi.company_id = p_company_id and v.status = 'active' and vt.code = 'purchase'
    and v.date > p_as_of
  order by vi.item_id, v.date asc, v.created_at asc;
$$;

revoke execute on function public.report_next_purchase_after(uuid, date) from public, anon, authenticated;

commit;

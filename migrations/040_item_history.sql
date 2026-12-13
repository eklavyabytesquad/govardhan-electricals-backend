-- Migration 040: full transaction history for one item — every
-- stock-moving voucher it's ever appeared on (purchase, sale, credit/
-- debit note, stock transfer/adjustment, opening stock, receipt/delivery
-- note), with the per-line profit on sale lines (same formula as
-- v_sales_profit / migration 023's item-cost method). Backs the new
-- per-item detail page under Items & Stock.
--
-- Run in Supabase Dashboard -> SQL Editor, after 039_sales_b2b_party_wise.sql.

begin;

create or replace function public.report_item_history(p_company_id uuid, p_item_id uuid)
returns table(
  voucher_id uuid,
  voucher_date date,
  voucher_no text,
  voucher_type_name text,
  voucher_type_code text,
  party_name text,
  qty_in numeric,
  qty_out numeric,
  rate numeric,
  cost_rate numeric,
  taxable_amount numeric,
  cgst numeric,
  sgst numeric,
  igst numeric,
  line_total numeric,
  profit numeric
)
language sql
stable
as $$
  select
    v.id,
    v.date,
    v.voucher_no,
    vt.name,
    vt.code,
    coalesce(l.name, '—'),
    vi.qty_in,
    vi.qty_out,
    vi.rate,
    vi.cost_rate,
    vi.taxable_amount,
    vi.cgst,
    vi.sgst,
    vi.igst,
    vi.line_total,
    case when vt.code = 'sales' and vi.qty_out > 0
      then (vi.rate - coalesce(vi.cost_rate, 0)) * vi.qty_out - coalesce(vi.discount_amount, 0)
      else null end
  from public.voucher_items vi
  join public.vouchers v on v.company_id = vi.company_id and v.id = vi.voucher_id
  join public.voucher_types vt on vt.company_id = v.company_id and vt.id = v.voucher_type_id
  left join public.ledgers l on l.company_id = v.company_id and l.id = v.party_ledger_id
  where vi.company_id = p_company_id and vi.item_id = p_item_id
    and v.status = 'active' and vt.stock_effect <> 'none'
  order by v.date, v.created_at;
$$;

revoke execute on function public.report_item_history(uuid, uuid) from public, anon, authenticated;

commit;

-- Migration 024: HSN-wise summary report (sales) for a date range — the
-- "HSN Summary" table GST returns (GSTR-1) need: every HSN code sold,
-- grouped with its GST rate, total quantity, taxable value, and tax split.
--
-- Run in Supabase Dashboard -> SQL Editor, after 023_item_cost_profit.sql.

begin;

create or replace function public.report_hsn_summary(p_company_id uuid, p_from date, p_to date)
returns table(
  hsn_code text,
  gst_rate numeric,
  total_qty numeric,
  taxable_value numeric,
  cgst numeric,
  sgst numeric,
  igst numeric,
  total_value numeric
)
language sql
stable
as $$
  select
    coalesce(i.hsn_code, '-')               as hsn_code,
    vi.gst_rate,
    sum(vi.qty_out)                          as total_qty,
    sum(vi.taxable_amount)                   as taxable_value,
    sum(vi.cgst)                             as cgst,
    sum(vi.sgst)                             as sgst,
    sum(vi.igst)                             as igst,
    sum(vi.taxable_amount + vi.cgst + vi.sgst + vi.igst) as total_value
  from public.voucher_items vi
  join public.vouchers v on v.company_id = vi.company_id and v.id = vi.voucher_id
  join public.voucher_types vt on vt.company_id = v.company_id and vt.id = v.voucher_type_id
  join public.items i on i.company_id = vi.company_id and i.id = vi.item_id
  where vi.company_id = p_company_id and v.status = 'active' and vt.code = 'sales'
    and v.date >= p_from and v.date <= p_to
  group by coalesce(i.hsn_code, '-'), vi.gst_rate
  order by hsn_code, vi.gst_rate;
$$;

revoke execute on function public.report_hsn_summary(uuid, date, date) from public, anon, authenticated;

commit;

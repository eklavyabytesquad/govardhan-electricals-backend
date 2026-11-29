-- Migration 025: HSN summary for BOTH sales and purchases, not just sales —
-- adds a p_type parameter ('sales' default, or 'purchase'). Purchase
-- vouchers carry their quantity in qty_in (sales use qty_out), so the
-- quantity column picked depends on which side is being summarized.
--
-- Run in Supabase Dashboard -> SQL Editor, after 024_hsn_summary_report.sql.

begin;

-- Replacing with an added (defaulted) parameter would leave Postgres with
-- two overloads of the same name, which makes a 3-arg call ambiguous —
-- drop the old 3-arg signature first so there's exactly one function.
drop function if exists public.report_hsn_summary(uuid, date, date);

create or replace function public.report_hsn_summary(p_company_id uuid, p_from date, p_to date, p_type text default 'sales')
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
    sum(case when p_type = 'purchase' then vi.qty_in else vi.qty_out end) as total_qty,
    sum(vi.taxable_amount)                   as taxable_value,
    sum(vi.cgst)                             as cgst,
    sum(vi.sgst)                             as sgst,
    sum(vi.igst)                             as igst,
    sum(vi.taxable_amount + vi.cgst + vi.sgst + vi.igst) as total_value
  from public.voucher_items vi
  join public.vouchers v on v.company_id = vi.company_id and v.id = vi.voucher_id
  join public.voucher_types vt on vt.company_id = v.company_id and vt.id = v.voucher_type_id
  join public.items i on i.company_id = vi.company_id and i.id = vi.item_id
  where vi.company_id = p_company_id and v.status = 'active' and vt.code = p_type
    and v.date >= p_from and v.date <= p_to
  group by coalesce(i.hsn_code, '-'), vi.gst_rate
  order by hsn_code, vi.gst_rate;
$$;

revoke execute on function public.report_hsn_summary(uuid, date, date, text) from public, anon, authenticated;

commit;

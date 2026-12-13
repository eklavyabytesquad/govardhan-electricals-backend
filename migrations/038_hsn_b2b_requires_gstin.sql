-- Migration 038: redefines B2B in report_hsn_summary / report_hsn_items
-- (migrations 032/033) to the real GST meaning — a party counts as B2B
-- only if its ledger has a GSTIN on file; every other sale (cash/bank
-- party, or a named customer with no GSTIN) is B2C. Replaces the earlier
-- "is this ledger Cash/Bank" rule, which wrongly put named-but-unregistered
-- customers into B2B.
--
-- Run in Supabase Dashboard -> SQL Editor, after 037_bill_outstanding_date.sql.

begin;

create or replace function public.report_hsn_summary(p_company_id uuid, p_from date, p_to date, p_type text default 'sales')
returns table(
  hsn_code text,
  gst_rate numeric,
  party_type text,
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
    case when p_type = 'sales' then
      case when l.gstin is not null and l.gstin <> '' then 'b2b' else 'b2c' end
    else null end                           as party_type,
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
  left join public.ledgers l on l.company_id = v.company_id and l.id = v.party_ledger_id
  where vi.company_id = p_company_id and v.status = 'active' and vt.code = p_type
    and v.date >= p_from and v.date <= p_to
  group by
    coalesce(i.hsn_code, '-'), vi.gst_rate,
    case when p_type = 'sales' then
      case when l.gstin is not null and l.gstin <> '' then 'b2b' else 'b2c' end
    else null end
  order by hsn_code, vi.gst_rate, party_type;
$$;

create or replace function public.report_hsn_items(p_company_id uuid, p_from date, p_to date, p_type text default 'sales')
returns table(
  hsn_code text,
  gst_rate numeric,
  party_type text,
  item_id uuid,
  item_name text,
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
    case when p_type = 'sales' then
      case when l.gstin is not null and l.gstin <> '' then 'b2b' else 'b2c' end
    else null end                           as party_type,
    i.id                                     as item_id,
    i.name                                   as item_name,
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
  left join public.ledgers l on l.company_id = v.company_id and l.id = v.party_ledger_id
  where vi.company_id = p_company_id and v.status = 'active' and vt.code = p_type
    and v.date >= p_from and v.date <= p_to
  group by
    coalesce(i.hsn_code, '-'), vi.gst_rate,
    case when p_type = 'sales' then
      case when l.gstin is not null and l.gstin <> '' then 'b2b' else 'b2c' end
    else null end,
    i.id, i.name
  order by hsn_code, vi.gst_rate, party_type, item_name;
$$;

revoke execute on function public.report_hsn_summary(uuid, date, date, text) from public, anon, authenticated;
revoke execute on function public.report_hsn_items(uuid, date, date, text) from public, anon, authenticated;

commit;

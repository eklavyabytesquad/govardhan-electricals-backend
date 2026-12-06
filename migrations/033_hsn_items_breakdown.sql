-- Migration 033: item-level breakdown behind each HSN-wise summary row —
-- backs the Reports page's "open this HSN to see its items, untick one to
-- exclude it from the total" feature. Same grouping/party_type logic as
-- migration 032's report_hsn_summary, just one extra level down to the
-- item, so the frontend can expand a row and recompute its totals
-- entirely client-side when the person unticks an item.
--
-- Run in Supabase Dashboard -> SQL Editor, after 032_hsn_summary_b2b_b2c.sql.

begin;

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
      case when l.system_role = 'cash' or g.name in ('Cash-in-Hand', 'Bank Accounts')
        then 'b2c' else 'b2b' end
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
  left join public.account_groups g on g.company_id = l.company_id and g.id = l.group_id
  where vi.company_id = p_company_id and v.status = 'active' and vt.code = p_type
    and v.date >= p_from and v.date <= p_to
  group by
    coalesce(i.hsn_code, '-'), vi.gst_rate,
    case when p_type = 'sales' then
      case when l.system_role = 'cash' or g.name in ('Cash-in-Hand', 'Bank Accounts')
        then 'b2c' else 'b2b' end
    else null end,
    i.id, i.name
  order by hsn_code, vi.gst_rate, party_type, item_name;
$$;

revoke execute on function public.report_hsn_items(uuid, date, date, text) from public, anon, authenticated;

commit;

-- Migration 032: splits the Sales side of report_hsn_summary (migrations
-- 024/025) into B2C vs B2B by who the voucher's party is — the Cash
-- ledger (system_role = 'cash') or any Bank ledger (used as a walk-in
-- counter sale, no named customer) counts as B2C; a real named party
-- ledger (e.g. a Sundry Debtor) counts as B2B. Purchase rows are
-- unaffected — party_type is just null there, same grouping as before.
--
-- Run in Supabase Dashboard -> SQL Editor, after 025_hsn_summary_sales_and_purchase.sql.

begin;

-- Changing the return type means the old 4-arg function has to be dropped
-- first — create or replace can't change a function's returns table shape.
drop function if exists public.report_hsn_summary(uuid, date, date, text);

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
      case when l.system_role = 'cash' or g.name in ('Cash-in-Hand', 'Bank Accounts')
        then 'b2c' else 'b2b' end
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
  left join public.account_groups g on g.company_id = l.company_id and g.id = l.group_id
  where vi.company_id = p_company_id and v.status = 'active' and vt.code = p_type
    and v.date >= p_from and v.date <= p_to
  group by
    coalesce(i.hsn_code, '-'), vi.gst_rate,
    case when p_type = 'sales' then
      case when l.system_role = 'cash' or g.name in ('Cash-in-Hand', 'Bank Accounts')
        then 'b2c' else 'b2b' end
    else null end
  order by hsn_code, vi.gst_rate, party_type;
$$;

revoke execute on function public.report_hsn_summary(uuid, date, date, text) from public, anon, authenticated;

commit;

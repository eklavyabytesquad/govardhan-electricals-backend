-- Migration 039: party-wise B2B sales listing for the Reports page's
-- Business Report — one row per sale voucher to a party with a GSTIN on
-- file (same B2B rule as migration 038), with its tax split and the net
-- round-off/other-charges amount pulled straight off ledger_entries so
-- the frontend doesn't have to reconstruct them per voucher.
--
-- Run in Supabase Dashboard -> SQL Editor, after 038_hsn_b2b_requires_gstin.sql.

begin;

create or replace function public.report_sales_b2b_party_wise(p_company_id uuid, p_from date, p_to date)
returns table(
  voucher_id uuid,
  sale_date date,
  voucher_no text,
  party_name text,
  gstin text,
  taxable_total numeric,
  cgst_total numeric,
  sgst_total numeric,
  igst_total numeric,
  round_off numeric,
  other_charges numeric,
  grand_total numeric
)
language sql
stable
as $$
  select
    v.id,
    v.date,
    v.voucher_no,
    l.name,
    l.gstin,
    coalesce(items.taxable_total, 0),
    coalesce(items.cgst_total, 0),
    coalesce(items.sgst_total, 0),
    coalesce(items.igst_total, 0),
    coalesce(ro.amount, 0),
    coalesce(oc.amount, 0),
    v.total_amount
  from public.vouchers v
  join public.voucher_types vt on vt.company_id = v.company_id and vt.id = v.voucher_type_id and vt.code = 'sales'
  join public.ledgers l on l.company_id = v.company_id and l.id = v.party_ledger_id
  left join lateral (
    select sum(vi.taxable_amount) as taxable_total, sum(vi.cgst) as cgst_total,
           sum(vi.sgst) as sgst_total, sum(vi.igst) as igst_total
      from public.voucher_items vi
     where vi.company_id = v.company_id and vi.voucher_id = v.id
  ) items on true
  left join lateral (
    select sum(le.credit - le.debit) as amount
      from public.ledger_entries le
      join public.ledgers rl on rl.company_id = le.company_id and rl.id = le.ledger_id
     where le.company_id = v.company_id and le.voucher_id = v.id and rl.system_role = 'round_off'
  ) ro on true
  left join lateral (
    select sum(le.credit - le.debit) as amount
      from public.ledger_entries le
      join public.ledgers rl on rl.company_id = le.company_id and rl.id = le.ledger_id
     where le.company_id = v.company_id and le.voucher_id = v.id
       and rl.id <> v.party_ledger_id
       and coalesce(rl.system_role, '') not in ('sales', 'cgst_output', 'sgst_output', 'igst_output', 'round_off')
  ) oc on true
  where v.company_id = p_company_id and v.status = 'active'
    and v.date >= p_from and v.date <= p_to
    and l.gstin is not null and l.gstin <> ''
  order by v.date, v.voucher_no;
$$;

revoke execute on function public.report_sales_b2b_party_wise(uuid, date, date) from public, anon, authenticated;

commit;

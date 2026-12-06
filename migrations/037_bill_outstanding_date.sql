-- Migration 037: adds bill_date to v_bill_outstanding (migration 010) —
-- the date of the original sale/purchase bill itself. The Payment/Receipt
-- bill-picker was sorting by due_date, which is almost always blank, so
-- the list came out in no useful order; it now sorts chronologically by
-- bill_date instead, and the frontend can show/highlight that date per
-- bill. bill_date is added as the LAST column (create or replace view
-- can't reorder or rename existing ones) so nothing already reading this
-- view by column position breaks.
--
-- Run in Supabase Dashboard -> SQL Editor, after 036_website_variant_description_images.sql.

begin;

create or replace view public.v_bill_outstanding as
select
  n.company_id,
  n.ledger_id,
  n.bill_voucher_id,
  n.bill_ref,
  n.due_date,
  n.amount as bill_amount,
  coalesce(a.settled, 0) as settled_amount,
  n.amount - coalesce(a.settled, 0) as outstanding_amount,
  case when n.due_date is not null and n.due_date < current_date
    then current_date - n.due_date else 0 end as days_overdue,
  n.bill_date
from (
  select ba.company_id, ba.ledger_id, ba.bill_voucher_id, ba.bill_ref, ba.due_date, ba.amount, v.date as bill_date
    from public.bill_allocations ba
    join public.vouchers v on v.company_id = ba.company_id and v.id = ba.voucher_id
   where ba.ref_type = 'new' and v.status = 'active'
) n
left join (
  select ba.company_id, ba.ledger_id, ba.bill_voucher_id, sum(ba.amount) as settled
    from public.bill_allocations ba
    join public.vouchers v on v.company_id = ba.company_id and v.id = ba.voucher_id
   where ba.ref_type = 'against' and v.status = 'active'
   group by ba.company_id, ba.ledger_id, ba.bill_voucher_id
) a on a.company_id = n.company_id and a.ledger_id = n.ledger_id and a.bill_voucher_id = n.bill_voucher_id;

revoke all on public.v_bill_outstanding from anon, authenticated;

commit;

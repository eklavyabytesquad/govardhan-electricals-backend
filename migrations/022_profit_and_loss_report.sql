-- Migration 022: a proper date-ranged Profit & Loss report.
--
-- The Reports page's existing "Profit & Loss" tab is all-time and assumes
-- opening stock is always zero (see its own comment) — fine for a brand
-- new company, wrong for anyone who's been trading a while and wants a
-- real "1-Apr to 26-Nov" style statement (Tally's Income & Expenditure /
-- Profit & Loss screen). This computes it properly for an arbitrary
-- [p_from, p_to] date range:
--   - opening_stock / closing_stock: the same weighted-average-cost method
--     v_stock_value already uses, just cut off at the day before p_from /
--     at p_to instead of "as of right now".
--   - sales / purchase / direct_income / direct_expense / indirect_income /
--     indirect_expense: net ledger movement WITHIN the range, classified
--     by each ledger's own account_groups row (name for Sales/Purchase
--     Accounts specifically, nature + affects_gross_profit for everything
--     else — so a custom sub-group the user creates under, say, Indirect
--     Expenses is still picked up correctly without this function needing
--     to know its name).
--
-- Run in Supabase Dashboard -> SQL Editor, after 021_gst_inclusive_rate.sql.

begin;

create or replace function public.report_profit_and_loss(p_company_id uuid, p_from date, p_to date)
returns jsonb
language plpgsql
as $$
declare
  v_opening_stock    numeric(14,2);
  v_closing_stock    numeric(14,2);
  v_sales            numeric(14,2);
  v_purchase         numeric(14,2);
  v_direct_income    numeric(14,2);
  v_direct_expense   numeric(14,2);
  v_indirect_income  numeric(14,2);
  v_indirect_expense numeric(14,2);
  v_gross_profit     numeric(14,2);
  v_net_profit       numeric(14,2);
begin
  select coalesce(sum(s.total_qty * s.avg_cost), 0) into v_opening_stock
  from (
    select vi.item_id,
      sum(vi.qty_in) - sum(vi.qty_out) as total_qty,
      case when sum(vi.qty_in) > 0 then sum(vi.qty_in * vi.rate) / sum(vi.qty_in) else 0 end as avg_cost
    from public.voucher_items vi
    join public.vouchers v on v.company_id = vi.company_id and v.id = vi.voucher_id
    join public.voucher_types vt on vt.company_id = v.company_id and vt.id = v.voucher_type_id
    where vi.company_id = p_company_id and v.status = 'active' and vt.stock_effect <> 'none'
      and v.date < p_from
    group by vi.item_id
  ) s;

  select coalesce(sum(s.total_qty * s.avg_cost), 0) into v_closing_stock
  from (
    select vi.item_id,
      sum(vi.qty_in) - sum(vi.qty_out) as total_qty,
      case when sum(vi.qty_in) > 0 then sum(vi.qty_in * vi.rate) / sum(vi.qty_in) else 0 end as avg_cost
    from public.voucher_items vi
    join public.vouchers v on v.company_id = vi.company_id and v.id = vi.voucher_id
    join public.voucher_types vt on vt.company_id = v.company_id and vt.id = v.voucher_type_id
    where vi.company_id = p_company_id and v.status = 'active' and vt.stock_effect <> 'none'
      and v.date <= p_to
    group by vi.item_id
  ) s;

  select
    coalesce(sum(case when g.name = 'Sales Accounts' then le.credit - le.debit else 0 end), 0),
    coalesce(sum(case when g.name = 'Purchase Accounts' then le.debit - le.credit else 0 end), 0),
    coalesce(sum(case when g.name <> 'Sales Accounts' and g.nature = 'income' and g.affects_gross_profit then le.credit - le.debit else 0 end), 0),
    coalesce(sum(case when g.name <> 'Purchase Accounts' and g.nature = 'expense' and g.affects_gross_profit then le.debit - le.credit else 0 end), 0),
    coalesce(sum(case when g.nature = 'income' and not g.affects_gross_profit then le.credit - le.debit else 0 end), 0),
    coalesce(sum(case when g.nature = 'expense' and not g.affects_gross_profit then le.debit - le.credit else 0 end), 0)
  into v_sales, v_purchase, v_direct_income, v_direct_expense, v_indirect_income, v_indirect_expense
  from public.ledger_entries le
  join public.ledgers l on l.company_id = le.company_id and l.id = le.ledger_id
  join public.account_groups g on g.company_id = l.company_id and g.id = l.group_id
  join public.vouchers v on v.company_id = le.company_id and v.id = le.voucher_id
  where le.company_id = p_company_id and v.status = 'active'
    and v.date >= p_from and v.date <= p_to;

  v_gross_profit := (v_sales + v_direct_income + v_closing_stock) - (v_opening_stock + v_purchase + v_direct_expense);
  v_net_profit := v_gross_profit + v_indirect_income - v_indirect_expense;

  return jsonb_build_object(
    'from', p_from, 'to', p_to,
    'opening_stock', v_opening_stock, 'closing_stock', v_closing_stock,
    'sales', v_sales, 'purchase', v_purchase,
    'direct_income', v_direct_income, 'direct_expense', v_direct_expense,
    'indirect_income', v_indirect_income, 'indirect_expense', v_indirect_expense,
    'gross_profit', v_gross_profit, 'net_profit', v_net_profit
  );
end;
$$;

revoke execute on function public.report_profit_and_loss(uuid, date, date) from public, anon, authenticated;

commit;

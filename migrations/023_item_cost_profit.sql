-- Migration 023: switch Gross Profit to the item-cost method —
-- sum of (selling price - cost price) x qty for every item actually SOLD
-- in the date range — instead of the Trading Account method (opening
-- stock + purchases vs. sales + closing stock). The two can legitimately
-- disagree in a month where a lot gets bought but not yet sold (the
-- Trading Account counts that as stock-on-hand, not a loss) — this method
-- answers the more direct question "how much did I actually make on what
-- I sold", using each line's own cost_rate (captured at the moment it was
-- sold — see VoucherForm.js's computed.builtLines) same as the existing
-- Sales Profit report (v_sales_profit, migration 010) already does per
-- line; this just sums it for a date range instead of per-voucher.
--
-- Run in Supabase Dashboard -> SQL Editor, after 022_profit_and_loss_report.sql.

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
  v_item_profit      numeric(14,2);
  v_gross_profit     numeric(14,2);
  v_net_profit       numeric(14,2);
begin
  -- Opening/closing stock are still returned for context (what's sitting
  -- on the shelf), but no longer feed into the profit figure itself.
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

  -- The actual profit figure: (selling price - cost price) x qty, less
  -- discount, for every sale line in the range — same per-line formula
  -- v_sales_profit already uses, just summed over the date range.
  select coalesce(sum((vi.rate - coalesce(vi.cost_rate, 0)) * vi.qty_out - coalesce(vi.discount_amount, 0)), 0)
    into v_item_profit
  from public.voucher_items vi
  join public.vouchers v on v.company_id = vi.company_id and v.id = vi.voucher_id
  join public.voucher_types vt on vt.company_id = v.company_id and vt.id = v.voucher_type_id
  where vi.company_id = p_company_id and v.status = 'active' and vt.code = 'sales' and vi.qty_out > 0
    and v.date >= p_from and v.date <= p_to;

  v_gross_profit := v_item_profit;
  v_net_profit := v_gross_profit + v_direct_income - v_direct_expense + v_indirect_income - v_indirect_expense;

  return jsonb_build_object(
    'from', p_from, 'to', p_to,
    'opening_stock', v_opening_stock, 'closing_stock', v_closing_stock,
    'sales', v_sales, 'purchase', v_purchase,
    'direct_income', v_direct_income, 'direct_expense', v_direct_expense,
    'indirect_income', v_indirect_income, 'indirect_expense', v_indirect_expense,
    'item_profit', v_item_profit,
    'gross_profit', v_gross_profit, 'net_profit', v_net_profit
  );
end;
$$;

revoke execute on function public.report_profit_and_loss(uuid, date, date) from public, anon, authenticated;

commit;

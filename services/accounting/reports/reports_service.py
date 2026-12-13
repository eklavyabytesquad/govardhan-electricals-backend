"""Read-only reports — every function here is a SELECT against the views
from migration 010 (v_stock_balance, v_stock_value, v_batch_expiry,
v_low_stock, v_ledger_balance, v_bill_outstanding, v_sales_profit). Nothing
is stored; everything is computed fresh on every call."""
import datetime
import supabase
from errors import ApiError
from services.company_service import require_member


def stock_balance(user_id, company_id, item_id=None, godown_id=None):
    require_member(user_id, company_id)
    filters = {"company_id": f"eq.{company_id}"}
    if item_id:
        filters["item_id"] = f"eq.{item_id}"
    if godown_id:
        filters["godown_id"] = f"eq.{godown_id}"
    return supabase.select("v_stock_balance", filters)


def stock_value(user_id, company_id, item_id=None):
    require_member(user_id, company_id)
    filters = {"company_id": f"eq.{company_id}"}
    if item_id:
        filters["item_id"] = f"eq.{item_id}"
    return supabase.select("v_stock_value", filters)


def batch_expiry(user_id, company_id, item_id=None):
    require_member(user_id, company_id)
    filters = {"company_id": f"eq.{company_id}"}
    if item_id:
        filters["item_id"] = f"eq.{item_id}"
    return supabase.select("v_batch_expiry", filters, order="expiry_date.asc")


def low_stock(user_id, company_id):
    require_member(user_id, company_id)
    return supabase.select("v_low_stock", {"company_id": f"eq.{company_id}"})


def item_history(user_id, company_id, item_id):
    """Every stock-moving voucher one item has ever appeared on — purchase,
    sale (with per-line profit), credit/debit note, stock transfer/
    adjustment, opening stock, receipt/delivery note (migration 040).
    Backs the item detail page under Items & Stock."""
    require_member(user_id, company_id)
    item_id = str(item_id or "")
    if not item_id:
        raise ApiError(400, "item_id is required")
    return supabase.rpc("report_item_history", {"p_company_id": company_id, "p_item_id": item_id})


def ledger_balance(user_id, company_id, ledger_id=None):
    require_member(user_id, company_id)
    filters = {"company_id": f"eq.{company_id}"}
    if ledger_id:
        filters["ledger_id"] = f"eq.{ledger_id}"
    return supabase.select("v_ledger_balance", filters)


def bill_outstanding(user_id, company_id, ledger_id=None):
    require_member(user_id, company_id)
    filters = {"company_id": f"eq.{company_id}"}
    if ledger_id:
        filters["ledger_id"] = f"eq.{ledger_id}"
    # Chronological by the bill's own date (migration 037) — due_date is
    # almost always blank, so sorting by that left the list in no
    # meaningful order.
    return supabase.select("v_bill_outstanding", filters, order="bill_date.asc,bill_ref.asc")


def sales_profit(user_id, company_id, voucher_id=None):
    require_member(user_id, company_id)
    filters = {"company_id": f"eq.{company_id}"}
    if voucher_id:
        filters["voucher_id"] = f"eq.{voucher_id}"
    return supabase.select("v_sales_profit", filters)


def ledger_transactions(user_id, company_id, ledger_id):
    """Every active voucher that touched one ledger, dated and in order —
    the Tally-style "ledger account" statement (migrations/012, 013). The
    frontend adds the running balance on top of opening_balance/opening_type
    (fetched separately from /api/accounting/ledgers), since that's cheap
    to do client-side and keeps this view a flat, cacheable list.

    Sorted by (date, created_at) — NOT (date, voucher_no): voucher_no is
    text, so "PMT/0001" sorts before "PUR/0001" alphabetically (M < U) even
    when the purchase was actually entered first. created_at is the real
    chronological order for same-day entries."""
    require_member(user_id, company_id)
    ledger_id = str(ledger_id or "")
    if not ledger_id:
        raise ApiError(400, "ledger_id is required")
    return supabase.select(
        "v_ledger_transactions",
        {"company_id": f"eq.{company_id}", "ledger_id": f"eq.{ledger_id}"},
        order="date.asc,created_at.asc",
    )


def profit_and_loss(user_id, company_id, date_from, date_to):
    """Date-ranged Profit & Loss (migration 022) — opening/closing stock and
    all the Trading/P&L account totals computed properly for [date_from,
    date_to], not the all-time, opening-stock-assumed-zero approximation."""
    require_member(user_id, company_id)
    date_from = str(date_from or "")
    date_to = str(date_to or "")
    if not date_from or not date_to:
        raise ApiError(400, "from and to dates are required")
    return supabase.rpc("report_profit_and_loss", {
        "p_company_id": company_id, "p_from": date_from, "p_to": date_to,
    })


def hsn_summary(user_id, company_id, date_from, date_to, voucher_type="sales"):
    """HSN-wise summary (migrations 024, 025) for a date range — HSN code,
    GST rate, qty, taxable value, and tax split, grouped the way GSTR-1's
    HSN Summary table expects. voucher_type is 'sales' (default) or
    'purchase' — purchase vouchers carry their quantity in qty_in rather
    than qty_out, which the RPC itself accounts for."""
    require_member(user_id, company_id)
    date_from = str(date_from or "")
    date_to = str(date_to or "")
    if not date_from or not date_to:
        raise ApiError(400, "from and to dates are required")
    if voucher_type not in ("sales", "purchase"):
        raise ApiError(400, "type must be 'sales' or 'purchase'")
    return supabase.rpc("report_hsn_summary", {
        "p_company_id": company_id, "p_from": date_from, "p_to": date_to, "p_type": voucher_type,
    })


def hsn_items(user_id, company_id, date_from, date_to, voucher_type="sales"):
    """Item-level breakdown behind each HSN summary row (migration 033) —
    backs the Reports page's "open this HSN to see its items, untick one
    to exclude it from the total" feature. Same shape as hsn_summary, one
    row per item instead of per HSN+rate."""
    require_member(user_id, company_id)
    date_from = str(date_from or "")
    date_to = str(date_to or "")
    if not date_from or not date_to:
        raise ApiError(400, "from and to dates are required")
    if voucher_type not in ("sales", "purchase"):
        raise ApiError(400, "type must be 'sales' or 'purchase'")
    return supabase.rpc("report_hsn_items", {
        "p_company_id": company_id, "p_from": date_from, "p_to": date_to, "p_type": voucher_type,
    })


def sales_b2b_party_wise(user_id, company_id, date_from, date_to):
    """Party-wise B2B sales listing (migration 039) — one row per sale
    voucher to a party with a GSTIN on file (same B2B rule as migration
    038's report_hsn_summary), with its tax split and the net round-off/
    other-charges amount already pulled off ledger_entries."""
    require_member(user_id, company_id)
    date_from = str(date_from or "")
    date_to = str(date_to or "")
    if not date_from or not date_to:
        raise ApiError(400, "from and to dates are required")
    return supabase.rpc("report_sales_b2b_party_wise", {
        "p_company_id": company_id, "p_from": date_from, "p_to": date_to,
    })


def stock_balance_as_of(user_id, company_id, as_of_date):
    """Stock balance per item as it stood on a given date (migration 029) —
    used to warn when a backdated sale is earlier than the item's own
    purchases, which the all-time stock-balance check can't catch once a
    later purchase has topped the item back up."""
    require_member(user_id, company_id)
    as_of_date = str(as_of_date or "")
    if not as_of_date:
        raise ApiError(400, "date is required")
    return supabase.rpc("report_stock_balance_as_of", {"p_company_id": company_id, "p_as_of": as_of_date})


def next_purchase_after(user_id, company_id, as_of_date):
    """For each item, the earliest active purchase dated strictly AFTER
    as_of_date (migration 030) — names exactly which purchase bill backfilled
    an item's stock, for the backdated-sale warning to point to."""
    require_member(user_id, company_id)
    as_of_date = str(as_of_date or "")
    if not as_of_date:
        raise ApiError(400, "date is required")
    return supabase.rpc("report_next_purchase_after", {"p_company_id": company_id, "p_as_of": as_of_date})


def item_last_rates(user_id, company_id):
    """Per item, the rate on the most recent active sale and the most
    recent active purchase (migration 028's v_item_last_rates) — lets the
    voucher form auto-fill a line's Rate with what was actually charged/
    paid last time, and show the last purchase rate as a cost reference
    while pricing a sale."""
    require_member(user_id, company_id)
    return supabase.select("v_item_last_rates", {"company_id": f"eq.{company_id}"})


def sales_daily(user_id, company_id, days=14):
    """Daily sales totals for the last N days (migration 014) — the
    dashboard's "today's sales" tile and trend graph both read this. Days
    with zero sales simply have no row; the frontend fills the gaps when
    drawing the chart so every day in the range still gets a bar."""
    require_member(user_id, company_id)
    try:
        days = max(1, min(int(days), 90))
    except (TypeError, ValueError):
        days = 14
    cutoff = (datetime.date.today() - datetime.timedelta(days=days - 1)).isoformat()
    return supabase.select(
        "v_sales_daily",
        {"company_id": f"eq.{company_id}", "date": f"gte.{cutoff}"},
        order="date.asc",
    )

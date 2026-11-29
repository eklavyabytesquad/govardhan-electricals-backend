"""Ledgers (table: ledgers) — customers, suppliers, cash, bank, expenses,
every name money moves to or from. Ledgers with a system_role (Cash, Sales
A/c, the GST ledgers...) are seeded automatically per company; system_role
itself is never settable through the API."""
import supabase
from errors import ApiError
from services.company_service import require_manager, require_member

COLS = (
    "id,company_id,name,group_id,opening_balance,opening_type,gstin,pan,aadhar,state_code,"
    "address,phone,email,credit_days,credit_limit,track_bills,system_role,is_active,"
    "created_at,updated_at"
)
FIELDS = (
    "name", "group_id", "opening_balance", "opening_type", "gstin", "pan", "aadhar", "state_code",
    "address", "phone", "email", "credit_days", "credit_limit", "track_bills", "is_active",
)


def _payload(data):
    return {f: data[f] for f in FIELDS if f in data}


def create(user_id, company_id, data):
    require_manager(user_id, company_id)
    name = str(data.get("name") or "").strip()
    if not name:
        raise ApiError(400, "Ledger name is required")
    if not data.get("group_id"):
        raise ApiError(400, "group_id is required")
    payload = {"company_id": company_id, "created_by": user_id, **_payload(data)}
    payload["name"] = name
    return supabase.insert("ledgers", payload)


def list_for_company(user_id, company_id):
    require_member(user_id, company_id)
    return supabase.select("ledgers", {"company_id": f"eq.{company_id}"}, COLS, order="name.asc")


def update(user_id, company_id, ledger_id, data):
    require_manager(user_id, company_id)
    ledger_id = str(ledger_id or "")
    if not ledger_id:
        raise ApiError(400, "id is required")
    payload = {"updated_by": user_id, **_payload(data)}
    if "name" in payload:
        payload["name"] = str(payload["name"]).strip()
        if not payload["name"]:
            raise ApiError(400, "Ledger name is required")
    rows = supabase.update("ledgers", {"id": f"eq.{ledger_id}", "company_id": f"eq.{company_id}"}, payload)
    if not rows:
        raise ApiError(404, "Ledger not found")
    return rows[0]


def delete_permanent(user_id, company_id, ledger_id):
    """Permanently removes a ledger — a real SQL DELETE, only possible when
    it's never been used anywhere (vouchers.party_ledger_id,
    ledger_entries.ledger_id and bill_allocations.ledger_id are all
    ON DELETE RESTRICT, migration 010), so Postgres itself refuses it
    otherwise. For a duplicate or a party added by mistake that never
    actually got billed — a party with real history can't be deleted at
    all, by design, same as items and vouchers."""
    require_manager(user_id, company_id)
    ledger_id = str(ledger_id or "")
    if not ledger_id:
        raise ApiError(400, "id is required")
    rows = supabase.select("ledgers", {"id": f"eq.{ledger_id}", "company_id": f"eq.{company_id}"}, "id,system_role", 1)
    if not rows:
        raise ApiError(404, "Ledger not found")
    if rows[0]["system_role"]:
        raise ApiError(403, "System ledgers (Cash, Sales A/c, GST ledgers, ...) can't be deleted")
    try:
        supabase.delete("ledgers", {"id": f"eq.{ledger_id}", "company_id": f"eq.{company_id}"})
    except supabase.SupabaseError as e:
        if e.code == "23503":
            raise ApiError(409, "Can't delete — this party has been used on a voucher. It has to stay for that voucher's history to make sense.")
        raise
    return {"id": ledger_id, "deleted": True}

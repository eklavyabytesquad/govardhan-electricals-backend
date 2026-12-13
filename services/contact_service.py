"""Contact / quote-request enquiries (table: enquiries) from the public
marketing site's contact form. The form itself isn't company-aware (it's
one bespoke public site, not a per-company storefront), so every
submission is tagged with that one site's company id (migration 042) —
the same company whose users can then see it in the dashboard."""
import supabase
from errors import ApiError
from services.company_service import require_member

# The public contact form belongs to this one company's site — hardcoded
# since the marketing site itself has no login/tenant concept of its own.
SITE_COMPANY_ID = "53b8e257-4f28-4a8f-b8b5-d4b5453de254"

COLS = "id,name,phone,email,message,created_at"


def submit(name, phone, email, message):
    name, phone = str(name or "").strip(), str(phone or "").strip()
    email, message = str(email or "").strip(), str(message or "").strip()
    if not name or not phone or not message:
        raise ApiError(400, "Name, phone and message are required")
    supabase.insert("enquiries", {
        "company_id": SITE_COMPANY_ID, "name": name, "phone": phone, "email": email or None, "message": message,
    })


def list_for_company(user_id, company_id):
    require_member(user_id, company_id)
    return supabase.select("enquiries", {"company_id": f"eq.{company_id}"}, COLS, order="created_at.desc")

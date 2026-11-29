"""GSTIN lookup via MastersIndia, through api.movesure.io — a third-party
GST registry data provider, unrelated to Supabase. `userGstin` just
identifies which of our two MastersIndia-connected GSTINs is billed for the
lookup; it has nothing to do with the GSTIN actually being looked up."""
import json
import os
import urllib.error
import urllib.parse
import urllib.request

import env  # noqa: F401 — loads .env.local into os.environ as a side effect
from errors import ApiError
from services.company_service import require_member

BASE_URL = "https://api.movesure.io/api/gstin-details"
USER_GSTIN = os.environ.get("MOVESURE_USER_GSTIN", "09COVPS5556J1ZT")


def lookup(user_id, company_id, gstin):
    require_member(user_id, company_id)
    gstin = str(gstin or "").strip().upper()
    if len(gstin) != 15:
        raise ApiError(400, "Enter a full 15-character GSTIN")

    url = f"{BASE_URL}?{urllib.parse.urlencode({'userGstin': USER_GSTIN, 'gstin': gstin})}"
    try:
        with urllib.request.urlopen(url, timeout=15) as res:
            data = json.loads(res.read())
    except urllib.error.HTTPError as e:
        raise ApiError(502, f"GSTIN lookup service returned an error ({e.code})")
    except urllib.error.URLError as e:
        raise ApiError(503, f"Cannot reach the GSTIN lookup service: {e.reason}")
    except ValueError:
        raise ApiError(502, "GSTIN lookup service returned an unreadable response")

    if str(data.get("status", "")).lower() != "success":
        raise ApiError(404, data.get("message") or f'"{gstin}" was not found.')

    address = ", ".join(p for p in [data.get("address1"), data.get("address2")] if p)
    return {
        "gstin": data.get("gstin_of_taxpayer") or gstin,
        "name": data.get("trade_name") or data.get("legal_name_of_business") or "",
        "legal_name": data.get("legal_name_of_business") or "",
        "address": address,
        "state_name": data.get("state_name") or "",
        "state_code": gstin[:2],
        "pincode": data.get("pincode") or "",
        "status": data.get("taxpayer_status") or "",
    }

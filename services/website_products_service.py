"""Website showcase products (table: website_products) — the image/title/
description/category cards shown on the public marketing site's home page
and Products page, editable from the dashboard's Website section. Images
live in the Supabase Storage "dump" bucket; this table just stores the
resulting public URL (see supabase.upload_file)."""
import uuid

import supabase
from errors import ApiError
from services.company_service import require_manager, require_member

COLS = "id,company_id,title,description,category,image_url,image_urls,price,sale_price,is_active,sort_order,created_at,updated_at"
FIELDS = ("title", "description", "category", "image_url", "image_urls", "price", "sale_price", "is_active", "sort_order")

# Supabase Storage bucket ids are case-sensitive in the API path — the
# actual bucket is named "DUMP" (all caps), not "dump".
STORAGE_BUCKET = "DUMP"


def _payload(data):
    payload = {f: data[f] for f in FIELDS if f in data}
    # image_url (used by every thumbnail/card view) stays the first photo
    # in the gallery, kept in sync automatically whenever the frontend
    # sends a new image_urls list without also sending image_url itself.
    if "image_urls" in payload and "image_url" not in payload:
        urls = payload["image_urls"] or []
        payload["image_url"] = urls[0] if urls else None
    return payload


def create(user_id, company_id, data):
    require_manager(user_id, company_id)
    title = str(data.get("title") or "").strip()
    if not title:
        raise ApiError(400, "Title is required")
    payload = {"company_id": company_id, "created_by": user_id, **_payload(data)}
    payload["title"] = title
    return supabase.insert("website_products", payload)


def list_for_company(user_id, company_id):
    require_member(user_id, company_id)
    return supabase.select("website_products", {"company_id": f"eq.{company_id}"}, COLS, order="sort_order.asc,created_at.desc")


def update(user_id, company_id, product_id, data):
    require_manager(user_id, company_id)
    product_id = str(product_id or "")
    if not product_id:
        raise ApiError(400, "id is required")
    payload = {"updated_by": user_id, **_payload(data)}
    if "title" in payload:
        payload["title"] = str(payload["title"]).strip()
        if not payload["title"]:
            raise ApiError(400, "Title is required")
    rows = supabase.update("website_products", {"id": f"eq.{product_id}", "company_id": f"eq.{company_id}"}, payload)
    if not rows:
        raise ApiError(404, "Product not found")
    return rows[0]


def delete_permanent(user_id, company_id, product_id):
    require_manager(user_id, company_id)
    product_id = str(product_id or "")
    if not product_id:
        raise ApiError(400, "id is required")
    supabase.delete("website_products", {"id": f"eq.{product_id}", "company_id": f"eq.{company_id}"})
    return {"id": product_id, "deleted": True}


def list_public():
    """NO auth — backs the public home/Products pages. Every active row
    across every company, since this is one bespoke marketing site, not
    per-company storefronts (see migration 031's own comment)."""
    return supabase.select("website_products", {"is_active": "eq.true"}, COLS, order="sort_order.asc,created_at.desc")


def upload_image(user_id, company_id, filename, content_type, data):
    """Uploads raw image bytes straight through to the Supabase Storage
    "dump" bucket and returns its public URL, for the dashboard form to
    save as image_url. No multipart parsing needed — the frontend posts
    the raw file bytes with its own Content-Type, read straight off the
    request body (see server.py's upload_website_product_image)."""
    require_manager(user_id, company_id)
    if not data:
        raise ApiError(400, "No file data received")
    if len(data) > 8_000_000:
        raise ApiError(413, "Image too large (max 8MB)")
    safe_name = "".join(c for c in (filename or "image") if c.isalnum() or c in "._-") or "image"
    path = f"website-products/{company_id}/{uuid.uuid4().hex}-{safe_name}"
    return {"url": supabase.upload_file(STORAGE_BUCKET, path, data, content_type or "application/octet-stream")}

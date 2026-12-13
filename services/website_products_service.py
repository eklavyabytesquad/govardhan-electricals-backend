"""Website showcase products (table: website_products) — the image/title/
description/category cards shown on the public marketing site's home page
and Products page, editable from the dashboard's Website section. Images
live in the Supabase Storage "dump" bucket; this table just stores the
resulting public URL (see supabase.upload_file)."""
import uuid

import supabase
from errors import ApiError
from services.company_service import require_manager, require_member

COLS = "id,company_id,title,description,category,image_url,image_urls,price,sale_price,variant_label,is_active,sort_order,created_at,updated_at"
FIELDS = ("title", "description", "category", "image_url", "image_urls", "price", "sale_price", "variant_label", "is_active", "sort_order")

VARIANT_COLS = "id,company_id,product_id,name,description,price,sale_price,image_urls,sort_order,created_at,updated_at"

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


def _attach_variants(products):
    """Nests each product's own variants (migration 035) under a
    "variants" key — one extra query for the whole list rather than one
    per product, same batching pattern as voucher_items on a voucher."""
    if not products:
        return products
    ids = ",".join(p["id"] for p in products)
    variants = supabase.select("website_product_variants", {"product_id": f"in.({ids})"}, VARIANT_COLS, order="sort_order.asc,created_at.asc")
    by_product = {}
    for v in variants:
        by_product.setdefault(v["product_id"], []).append(v)
    for p in products:
        p["variants"] = by_product.get(p["id"], [])
    return products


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
    rows = supabase.select("website_products", {"company_id": f"eq.{company_id}"}, COLS, order="sort_order.asc,created_at.desc")
    return _attach_variants(rows)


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
    rows = supabase.select("website_products", {"is_active": "eq.true"}, COLS, order="sort_order.asc,created_at.desc")
    return _attach_variants(rows)


def create_variant(user_id, company_id, data):
    require_manager(user_id, company_id)
    product_id = str(data.get("product_id") or "")
    name = str(data.get("name") or "").strip()
    if not product_id or not name:
        raise ApiError(400, "product_id and name are required")
    owned = supabase.select("website_products", {"id": f"eq.{product_id}", "company_id": f"eq.{company_id}"}, "id", 1)
    if not owned:
        raise ApiError(404, "Product not found")
    payload = {"company_id": company_id, "product_id": product_id, "name": name, "created_by": user_id}
    for f in ("description", "price", "sale_price", "image_urls", "sort_order"):
        if f in data:
            payload[f] = data[f]
    return supabase.insert("website_product_variants", payload)


def update_variant(user_id, company_id, variant_id, data):
    require_manager(user_id, company_id)
    variant_id = str(variant_id or "")
    if not variant_id:
        raise ApiError(400, "id is required")
    payload = {"updated_by": user_id}
    if "name" in data:
        name = str(data["name"]).strip()
        if not name:
            raise ApiError(400, "Name is required")
        payload["name"] = name
    for f in ("description", "price", "sale_price", "image_urls", "sort_order"):
        if f in data:
            payload[f] = data[f]
    rows = supabase.update("website_product_variants", {"id": f"eq.{variant_id}", "company_id": f"eq.{company_id}"}, payload)
    if not rows:
        raise ApiError(404, "Variant not found")
    return rows[0]


def delete_variant(user_id, company_id, variant_id):
    require_manager(user_id, company_id)
    variant_id = str(variant_id or "")
    if not variant_id:
        raise ApiError(400, "id is required")
    supabase.delete("website_product_variants", {"id": f"eq.{variant_id}", "company_id": f"eq.{company_id}"})
    return {"id": variant_id, "deleted": True}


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

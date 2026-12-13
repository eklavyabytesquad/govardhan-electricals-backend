-- Migration 042: ties the public contact form's enquiries (table:
-- enquiries, no company scoping until now) to the one company whose
-- public marketing site actually uses that form — this backend serves
-- several companies, and without this an enquiry would otherwise be
-- readable by any of them. Backfills existing rows to that same company
-- so they still show up once the dashboard's Enquiries page ships.
--
-- Run in Supabase Dashboard -> SQL Editor, after 041_website_product_variant_label.sql.

begin;

alter table public.enquiries
  add column if not exists company_id uuid references public.companies(id) on delete cascade;

update public.enquiries
   set company_id = '53b8e257-4f28-4a8f-b8b5-d4b5453de254'
 where company_id is null;

create index if not exists enquiries_company_idx on public.enquiries(company_id);

commit;

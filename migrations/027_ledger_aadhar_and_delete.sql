-- Migration 027: Aadhaar number on ledgers (parties), alongside the
-- existing PAN/GSTIN fields. Permanent delete for a ledger needs no new
-- SQL — vouchers.party_ledger_id, ledger_entries.ledger_id and
-- bill_allocations.ledger_id are already ON DELETE RESTRICT (migration
-- 010), so Postgres itself refuses to delete any ledger that's actually
-- been used anywhere; a genuinely unused one just deletes with a plain
-- REST DELETE, same pattern as items/vouchers permanent delete.
--
-- Run in Supabase Dashboard -> SQL Editor, after 026_renumber_voucher.sql.

begin;

alter table public.ledgers
  add column if not exists aadhar text;

commit;

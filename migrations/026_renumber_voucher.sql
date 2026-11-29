-- Migration 026: move an existing voucher to a different number, freeing
-- up its old number for reuse (e.g. INV/0001 -> INV/0002, so INV/0001 is
-- free to use on some other bill later). A plain PATCH on vouchers.voucher_no
-- would leave bill_allocations.bill_ref (snapshotted at save_voucher time,
-- not a live reference) showing the OLD number on the Outstanding Bills
-- report, so this does both updates in one transaction.
--
-- Run in Supabase Dashboard -> SQL Editor, after 025_hsn_summary_sales_and_purchase.sql.

begin;

create or replace function public.rename_voucher_number(p_company_id uuid, p_voucher_id uuid, p_new_voucher_no text, p_user_id uuid)
returns jsonb
language plpgsql
as $$
declare
  v_old_no text;
  v_status text;
begin
  select voucher_no, status into v_old_no, v_status
    from public.vouchers
   where company_id = p_company_id and id = p_voucher_id
   for update;

  if v_old_no is null then
    raise exception 'Voucher not found in this company';
  end if;
  if v_status <> 'active' then
    raise exception 'Only an active voucher can be renumbered (this one is %)', v_status;
  end if;
  if p_new_voucher_no is null or p_new_voucher_no = '' then
    raise exception 'A new voucher number is required';
  end if;

  if p_new_voucher_no = v_old_no then
    return jsonb_build_object('id', p_voucher_id, 'voucher_no', v_old_no, 'old_voucher_no', v_old_no);
  end if;

  update public.vouchers
     set voucher_no = p_new_voucher_no, updated_by = p_user_id, updated_at = now()
   where id = p_voucher_id;

  -- Keep the "new bill" reference text in sync so Outstanding Bills shows
  -- the current number, not the one this voucher was renamed from.
  update public.bill_allocations
     set bill_ref = p_new_voucher_no
   where voucher_id = p_voucher_id and ref_type = 'new' and bill_ref = v_old_no;

  return jsonb_build_object('id', p_voucher_id, 'voucher_no', p_new_voucher_no, 'old_voucher_no', v_old_no);
end;
$$;

revoke execute on function public.rename_voucher_number(uuid, uuid, text, uuid) from public, anon, authenticated;

commit;

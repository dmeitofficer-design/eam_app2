-- ============================================================
-- EAM Platform - Migration 022   (run after 021)
-- Rejecting an edit of an approved challan brings the approved
-- version back. Rejecting a new challan still marks it rejected.
-- Safe to run again.
-- ============================================================

-- The last approved version, kept only while an edit waits for review.
ALTER TABLE public.delivery_challans ADD COLUMN IF NOT EXISTS approved_version JSONB;

-- save_challan() updates the challan before it replaces the items, so the
-- items read here are still the approved ones.
CREATE OR REPLACE FUNCTION public.keep_approved_challan()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  IF NEW.approval_status = 'approved' THEN
    NEW.approved_version := NULL;
  ELSIF OLD.approval_status = 'approved' AND NEW.approval_status = 'pending' THEN
    NEW.approved_version := (to_jsonb(OLD) - 'approved_version') || jsonb_build_object('items',
      (SELECT coalesce(jsonb_agg(to_jsonb(i) ORDER BY i.line_no), '[]'::jsonb)
         FROM public.delivery_challan_items i WHERE i.challan_id = OLD.id));
  END IF;
  RETURN NEW;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.keep_approved_challan() FROM anon, authenticated, public;

DROP TRIGGER IF EXISTS keep_approved_challan ON public.delivery_challans;
CREATE TRIGGER keep_approved_challan
  BEFORE UPDATE ON public.delivery_challans
  FOR EACH ROW EXECUTE FUNCTION public.keep_approved_challan();

CREATE OR REPLACE FUNCTION public.review_challan(p_id uuid, approve boolean, reason text DEFAULT NULL)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  r         public.delivery_challans%ROWTYPE;
  v         public.delivery_challans%ROWTYPE;
  v_name    text;
  v_restore boolean;
BEGIN
  IF NOT (public.can_approve_challans() AND public.session_is_active()) THEN
    RAISE EXCEPTION 'Only managers and admins can approve challans' USING ERRCODE = '42501';
  END IF;
  SELECT * INTO r FROM public.delivery_challans WHERE id = p_id FOR UPDATE;
  IF NOT FOUND OR r.approval_status <> 'pending' THEN
    RAISE EXCEPTION 'This challan was already reviewed';
  END IF;
  SELECT coalesce(nullif(trim(full_name), ''), email) INTO v_name
    FROM public.profiles WHERE id = auth.uid();
  v_restore := NOT approve AND r.approved_version IS NOT NULL;

  IF v_restore THEN
    v := jsonb_populate_record(NULL::public.delivery_challans, r.approved_version);
    -- Void and delete-request state are not part of an edit, so they stay.
    -- Linked customers and users may have been deleted meanwhile.
    UPDATE public.delivery_challans SET
      file_no             = v.file_no,
      challan_date        = v.challan_date,
      client_id           = (SELECT id FROM public.hospital_clients WHERE id = v.client_id),
      client_name         = v.client_name,
      client_address      = v.client_address,
      to_dept             = v.to_dept,
      deliver_client_id   = (SELECT id FROM public.hospital_clients WHERE id = v.deliver_client_id),
      delivery_address    = v.delivery_address,
      contact_name        = v.contact_name,
      contact_phone       = v.contact_phone,
      subject             = v.subject,
      quotation_no        = v.quotation_no,
      quotation_date      = v.quotation_date,
      work_order_no       = v.work_order_no,
      work_order_date     = v.work_order_date,
      delivery_order_no   = v.delivery_order_no,
      delivery_order_date = v.delivery_order_date,
      extra_refs          = v.extra_refs,
      note                = v.note,
      approval_status     = 'approved',
      rejection_reason    = NULL,
      reviewed_by         = (SELECT id FROM auth.users WHERE id = v.reviewed_by),
      reviewed_by_name    = v.reviewed_by_name,
      reviewed_at         = v.reviewed_at,
      updated_at          = v.updated_at,
      updated_by          = (SELECT id FROM auth.users WHERE id = v.updated_by),
      updated_by_name     = v.updated_by_name
    WHERE id = p_id;

    -- Not a delete of the challan, so the rejected lines skip the trash.
    DELETE FROM public.delivery_challan_items WHERE challan_id = p_id;
    INSERT INTO public.delivery_challan_items
      (id, challan_id, line_no, description, brand, model, origin, serials, qty, unit, warranty_months, remarks)
    SELECT i.id, p_id, i.line_no, i.description, i.brand, i.model, i.origin, i.serials, i.qty, i.unit,
           i.warranty_months, i.remarks
      FROM jsonb_populate_recordset(NULL::public.delivery_challan_items, r.approved_version -> 'items') i;
  ELSE
    UPDATE public.delivery_challans
       SET approval_status  = CASE WHEN approve THEN 'approved' ELSE 'rejected' END,
           rejection_reason = CASE WHEN approve THEN NULL ELSE nullif(trim(reason), '') END,
           reviewed_by      = auth.uid(),
           reviewed_by_name = v_name,
           reviewed_at      = now()
     WHERE id = p_id;
  END IF;

  PERFORM public.notify_user(r.updated_by,
    CASE WHEN v_restore THEN 'Edit of challan ' ELSE 'Challan ' END
      || r.challan_no || CASE WHEN approve THEN ' approved' ELSE ' rejected' END,
    r.client_name || CASE WHEN v_restore THEN ' · the approved version is back' ELSE '' END
      || CASE WHEN NOT approve AND coalesce(trim(reason), '') <> ''
              THEN ' — ' || trim(reason) ELSE '' END,
    '/challans/' || p_id);
END;
$$;
REVOKE EXECUTE ON FUNCTION public.review_challan(uuid, boolean, text) FROM anon, public;
GRANT EXECUTE ON FUNCTION public.review_challan(uuid, boolean, text) TO authenticated;

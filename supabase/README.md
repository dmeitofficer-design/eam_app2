# Supabase setup

Run migrations in order in **Dashboard → SQL Editor**. Each file is safe to
run again.

## Roles

| Role (`app_role`) | In the app   | Can do |
| ----------------- | ------------ | ------ |
| `user`            | Viewer       | View clients, machines' basic info and warranty |
| `store_keeper`    | Store Keeper | Viewer access + Delivery Challan portal. Challans they create, edit or delete wait for a manager / admin |
| `accountant`      | Accountant   | Viewer access + purchase bills + Delivery Challan portal (challan changes wait for approval) |
| `manager`         | Manager      | Viewer access + purchases + Delivery Challan portal: creates, edits, approves, voids and deletes challans (admins are notified); restores challans from the Trash |
| `data_entry`      | Data Entry   | Viewer access + add clients, and machines to existing clients. Submissions stay hidden from others until an admin approves them |
| `admin`           | Admin        | Everything except deleting; approves submissions; full machine details; create Viewer / Data Entry users. Deleting sends a request to a super admin |
| `super_admin`     | Super Admin  | Everything, including deleting data, approving deletion requests, creating admins, banning and deleting users |

## One-time steps for Phase 1

1. **Run `006_role_values.sql`, then `007_roles_users_audit.sql`.**
   Run them as two separate runs: 006 must finish before 007 can use the new role values.

2. **Deploy the `manage-users` Edge Function.** It creates, bans and deletes
   users with the service-role key, which must never be inside the app.
   - Dashboard → **Edge Functions** → **Deploy a new function** → **Via Editor**
   - Name it exactly `manage-users`, paste `functions/manage-users/index.ts`, deploy.
   - Keep "Verify JWT" on (the default).
   - Or, with the Supabase CLI: `supabase functions deploy manage-users`.

3. **Turn off public sign-ups.** Accounts are now created only from the app's
   **Users** page. Dashboard → **Authentication → Sign In / Providers** →
   turn off **Allow new users to sign up**. Creating users from the app
   still works.

4. **Put the reset code in the password-reset email.** The app's
   "Forgot password?" asks for a code. Dashboard → **Authentication →
   Emails → Reset Password**, and add the code to the template, e.g.:

   ```html
   <h2>Reset your password</h2>
   <p>Your reset code is: <strong>{{ .Token }}</strong></p>
   <p>Enter it in the DME Client Manager app. It expires soon.</p>
   ```

5. **Make sure you are a super admin.** Find your user id under
   Authentication → Users, then:

   ```sql
   update public.profiles set role = 'super_admin' where id = '<your-user-id>';
   ```

## Phase 2: approvals and notifications

Run `008_approvals_notifications.sql` (after 007). It adds:

- `approval_status` on clients and machines. Everything that already exists
  stays `approved`; data entry submissions start as `pending`.
- `notifications`: the in-app inbox (bell icon). Rows are written by
  database triggers only; the app checks for new ones every 30 seconds.
- `deletion_requests` and `review_deletion_request()`: admins request,
  super admins approve (which deletes the record) or reject.
- A storage rule letting data entry operators upload the invoice PDF of
  their own pending machine.

## Phase 3: IT purchase bills

Run `010_purchases.sql`, then `011_purchase_data.sql` (after 009). Both are
safe to run again. They add:

- `purchase_vendors`, `purchase_bills`, `purchase_bill_items`,
  `purchase_item_serials`: the vendor bills for the PCs and parts sent with
  client machines, 72 bills loaded from the scanned bills PDF.
- `purchase_item_serials.machine_id`: links a part to the client machine it
  went into. Empty until assigned in the app; deleting the machine clears it.
- `purchase_warranty_status` view: warranty end date and status per serial.
- Admins and super admins only (prices are confidential). Admins add and
  edit; super admins delete. Viewers and data entry operators see nothing.

`011` is generated from `C:\VSCODE\IT Purchases\data\bills.jsonl` by
`python scripts/build_seed.py` in that folder. Fix bill data there and
regenerate, rather than editing `011` by hand.

## Phase 4: Add bill (manual, OCR scan, AI-fill)

1. Run `012_create_purchase_bill.sql` (after 010). It adds
   `create_purchase_bill()`, which the app's Add bill form uses to save a
   whole bill in one transaction. Admins and super admins only.

2. **AI-fill only** (Manual and OCR scan work without this):
   - Create a free API key in Google AI Studio (https://aistudio.google.com),
     signed in with the company Google account.
   - Deploy the `scan-bill` Edge Function: Dashboard → **Edge Functions** →
     **Deploy a new function** → **Via Editor**, name it exactly `scan-bill`,
     paste `functions/scan-bill/index.ts`, deploy. Keep "Verify JWT" on.
     Or with the CLI: `supabase functions deploy scan-bill`.
   - Dashboard → **Edge Functions** → **Secrets**: add `GEMINI_API_KEY`
     with the key. Optional: `GEMINI_MODEL` (default `gemini-flash-latest`)
     if Google retires that name.

   On the free tier Google may use the bill images to improve its
   products. The app shows these terms and asks for agreement before every
   AI-fill.

OCR scan uses Google ML Kit on the phone (offline, nothing uploaded). It
runs on Android only; on Windows the option is shown as unavailable.

## Phase 5: smartHr bridge (client map pins)

1. `016_client_location.sql` adds `latitude`, `longitude`,
   `location_set_at`, `location_set_by` to `hospital_clients`. Both
   coordinates or neither, inside Bangladesh. In the app only admins can
   set, move or clear a pin (client detail → Map pin).
2. `smarthr-bridge` Edge Function (`supabase functions deploy smarthr-bridge --no-verify-jwt`):
   smartHr searches approved clients and fills an **empty** pin. It never
   overwrites one. Contract: `smartHr/docs/eam-clients-integration.md`.
3. Secret, same value in both projects:
   `supabase secrets set SMARTHR_BRIDGE_SECRET=…` here, `EAM_BRIDGE_SECRET` in smartHr.
   Until it is set, the bridge refuses every request.

Tests: `deno test supabase/functions/smarthr-bridge/` and
`supabase test db --linked` (needs Docker running).

### Service history (EAM ← smartHr)

`smarthr-history` Edge Function (JWT verified, data entry and above) reads a
client's visits and jobs from smartHr's `eam-history` with the same shared
secret. Secret `SMARTHR_HISTORY_URL` holds that function's URL. Contract:
`docs/smarthr-service-history.md`.

## Phase 6: Trash, editing purchase bills

Run `017_trash.sql` (after 016). It adds:

- **Trash**: everything deleted (clients, machines, engineers, config
  options, purchase bills, with their parts / items / serials) is copied
  to `trash` first. Super admins see it from **Approvals → Trash**, and can
  restore it (same ids, bill numbers and "added by") or delete it for good.
- Kept for `app_settings.trash_retention_days` days (default 3; super
  admins change it on the Trash page). `pg_cron` job `purge-trash` runs
  hourly and removes older batches.
- `update_purchase_bill()`: edit a whole bill; serials keep their machine
  link. Deletion requests may target purchase bills.
- Fixes `set_audit_fields()`, which failed on any edit of a purchase bill.

Storage files (machine invoice PDFs) are not deleted with their machine,
then or now.

## Phase 7: Delivery Challan portal

Run `019_portal_role_values.sql` on its own, then `020_delivery_challans.sql`, `021_challan_fixes.sql`
`022_challan_restore_rejected_edit.sql`, `023_challan_films_reset.sql`
`024_challan_workstation.sql` (FPD workstation kept on the item line)
`026_challan_film_packets.sql` (films counted as cartons + packets + pcs)
`027_bills.sql` (bills against challans, INV numbers; billed challans are locked)
`028_company_settings.sql` (bank, signatory, VAT/AIT defaults for bills; last prices)
`029_bill_payments.sql` (payments against bills; paid bills can't be voided)
and `030_letterhead.sql` (letterhead image for bills / challans, `letterheads` storage bucket)
(a new enum value can't be used in the run that adds it). Then redeploy the
`manage-users` Edge Function so admins can create managers and store keepers.

- Portal rights are separate from the client manager's role levels: store
  keeper, accountant and manager stay viewers there (no engineers, no machine
  config). Operators (`data_entry`) and viewers never see the portal.
- `delivery_challans` / `delivery_challan_items` are read-only to the app;
  every write is an RPC (`save_challan`, `review_challan`, `void_challan`,
  `delete_challan`, `review_challan_delete`) that applies the approval rules.
- Challan numbers: `CN0001`, `CN0002`… from `challan_no_seq`, unique, never
  changed. Old challans imported from the SQL editor keep the number they
  bring, e.g. `O3415`.
- Rejecting an edit of an approved challan brings the approved version back.
- Items can carry a film size (11X14) and a second count (20 Pkt + 04 Carton).
- `reset_challans()` (super admin, Challans screen): deletes every CN challan for good and restarts at CN0001.
- A customer typed in that isn't a client yet is added as a pending client.
- Deleted challans go to the Trash; managers and admins can restore them,
  only super admins delete them for good.
- Tests: `supabase test db --linked` runs `tests/020_delivery_challans_test.sql`.


## Push notifications

Run `031_push_notifications.sql`. From then on every inbox notification also
pops up as a system notification in the open app (Windows, Android, web), and
managers / admins get a reminder at 10:00 and 16:00 while challans, bills or
delete requests still wait for approval. The Windows app starts with Windows
and keeps running in the tray when its window is closed.

Android phones also get pushes while the app is closed, after this one-time
setup (until then, they only notify while the app is open):

1. **Firebase project** (free): [console.firebase.google.com](https://console.firebase.google.com)
   → Add project → add an **Android app** with package name
   `com.example.eam_platform`. From its `google-services.json` add to `.env`
   (and to the `ENV_FILE` GitHub secret), then build a new release:
   ```
   FIREBASE_APP_ID=<client.client_info.mobilesdk_app_id>
   FIREBASE_API_KEY=<client.api_key.current_key>
   FIREBASE_SENDER_ID=<project_info.project_number>
   FIREBASE_PROJECT_ID=<project_info.project_id>
   ```
2. **Service account**: Firebase → Project settings → Service accounts →
   Generate new private key (a JSON file; keep it secret).
3. **Deploy the `push` Edge Function** without JWT verification, with its secrets:
   ```
   supabase functions deploy push --no-verify-jwt
   supabase secrets set PUSH_SECRET=<long random text> FCM_SERVICE_ACCOUNT="$(cat service-account.json)"
   ```
4. **Tell the database where to send pushes** (SQL editor, once):
   ```sql
   select vault.create_secret('https://<project-ref>.supabase.co/functions/v1/push', 'push_url');
   select vault.create_secret('<the same long random text>', 'push_secret');
   ```

- Phones register when someone signs in and are removed on sign-out.
- Tests: `deno test supabase/functions/push/` and
  `supabase test db --linked` (`tests/031_push_notifications_test.sql`).

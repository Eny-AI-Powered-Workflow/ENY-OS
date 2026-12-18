<!-- /home/obed/Documents/Eny_consulting/README.md -->

001. Next step in line for my phase 1 and2, will be ugrading soonest

# ENY Consulting Platform

Unified RBAC platform: one login, one permission system. Agents and tools
mount as modules instead of separate apps and URLs.

See `ROADMAP.md` for the full phase-by-phase build plan and `CLAUDE.md` for
AI coding tool instructions (also mirrored at `.github/copilot-instructions.md`).

## Local setup (Phase 1)

1. Backend: `cd backend && cp .env.example .env` (fill in Supabase URL, JWT
   secret, service role key, Claude key -- GHL/n8n keys can wait, mock
   fallbacks cover them for now), then:

   Qs I'm still in the dev mode, will maek everything fall in place

       pip install -r requirements.txt
       uvicorn app.main:app --reload

2. To create the complete application schema in a **new, empty Supabase
   project**, copy the contents of `supabase/restore_all_migrations.sql` into
   the Supabase SQL Editor and run it once. It combines all SQL migrations in
   order, including the reference roles, permissions, and migration-seeded
   knowledge content. Do not run it against an existing database or rerun it:
   it is a one-time bootstrap, not an incremental update. It does not restore
   lost user accounts, passwords, or business records; recreate/invite Auth
   users and assign their roles after the schema is in place. The bundle does
   not include standalone test-user or reset scripts.

   The feature-specific migration instructions below are for incrementally
   upgrading an existing database. A project initialized with the full restore
   script already has those migrations; do not apply them a second time.

   To enable the existing Student Success API for Customer Success and
   explicitly grant CEO access to all current Customer Success scopes, apply
   `supabase/migrations/0031_customer_success_rbac.sql` after the earlier
   migrations have been applied in order. Verify the grants with seeded roles
   in a non-production Supabase project before rollout.

   Migration `supabase/migrations/0032_programs_manager_student_read.sql`
   grants Programs & Operations the existing read-only `students:read` scope
   needed for Student Success oversight. Apply it after 0031 and verify the
   role grant in non-production before using the Student Success API.

   Migration `supabase/migrations/0033_customer_success_least_privilege.sql`
   replaces Customer Success' unused broad `students:write` grant with
   operation-specific scopes and adds provider-specific payment-read scopes.
   Apply it after 0032. GHL reads use the existing private integration and
   Paystack results are limited to provider-reported NGN transactions. Configure
   `PAYSTACK_SECRET_KEY` in the backend environment and set
   `CUSTOMER_SUCCESS_SHEETS_SERVICE_ACCOUNT_JSON`,
   `CUSTOMER_SUCCESS_PROGRAM_SHEET_ID`, and
   `CUSTOMER_SUCCESS_PROGRAM_SHEET_RANGE`. Grant that service account viewer
   access to the Program Sheet. Its spreadsheet ID and service-account JSON
   must remain in backend-managed environment secrets, never in the frontend
   or source control.

   Student Success enrollment rosters and payments read from the existing GHL
   private integration. Configure `GHL_PRIVATE_TOKEN` and `GHL_LOCATION_ID`
   only in the backend environment. Apply
   `supabase/migrations/0059_kajabi_to_ghl.sql` to grant `payments:ghl:read`
   and revoke the legacy Kajabi payment scope.

   For Marketing phases 9–12, apply the next unapplied migrations in order:
   `supabase/migrations/0022_marketing_video_analytics.sql` and
   `supabase/migrations/0023_marketing_governance_reporting.sql`. Configure
   provider credentials in the backend environment only; see
   `backend/.env.example` for OpenAI embeddings/transcription, private media
   storage, optional Canva, GHL email consent, and reporting thresholds.
   `OPENAI_API_KEY` enables both embeddings and transcription.
   `OPENAI_TRANSCRIPTION_MODEL` defaults to `whisper-1` to preserve timestamped
   segments used by video clip recommendations; set it to `gpt-transcribe` for
   text transcription without segment timing metadata. Email scheduling requires
   `GHL_MARKETING_CONSENT_FIELD_ID` to identify a GHL custom field that contains
   an explicit opt-in value. The Render backend build installs FFmpeg; it is
   required to extract audio from uploaded videos before transcription.

   The Graphic & Funnel Designer foundation uses
   `supabase/migrations/0024_graphic_designer_foundation.sql`. It adds the
   `graphic_designer` role and audience-scoped design permissions. After
   applying `supabase/migrations/0042_ceo_user_management.sql`, the CEO assigns
   this and other non-CEO roles from CEO Cockpit → Accounts and role approvals.
   Roles are authoritative in `user_roles`; do not put them in user-editable
   Supabase Auth metadata. Start with
   `GRAPHIC_DESIGN_FOUNDATION_TEMPLATE.md` and enter only approved source
   material in the Designer workspace. For Designer requests, private asset
   files, and manual template production, apply
   `supabase/migrations/0025_design_requests_assets_templates.sql` after 0024.
   `SUPABASE_DESIGN_ASSET_BUCKET` (default `design-assets`) and
   `DESIGN_ASSET_MAX_UPLOAD_MB` (default `50`) are optional backend settings;
   they are not secrets. Storage access uses the existing Supabase service-role
   key on the backend only. Canva API credentials are not needed for this
   manual-template phase; store approved Canva template links in the workspace.

   SOP knowledge publishing accepts Markdown and plain text, plus searchable
   PDF, Word (`.docx`), and PowerPoint (`.pptx`) files. The backend extracts
   document text and sends it through the existing role-scoped chunking and
   embedding pipeline; scanned PDFs must be OCR-processed before upload.
   `KNOWLEDGE_MAX_UPLOAD_MB` controls the document upload limit (default `25`).

   Google sign-in also creates new Supabase Auth accounts. In Supabase
   Authentication → Providers, enable Google and enter the OAuth client ID and
   secret from Google Cloud Console. Add the Supabase Google callback URL shown
   in that provider's settings (usually
   `https://<project-ref>.supabase.co/auth/v1/callback`) to the Google OAuth
   client's authorized redirect URIs. In Supabase Authentication → URL
   Configuration, set **Site URL** to the canonical production frontend origin
   (for example, `https://eny-os.vercel.app`) and add the exact
   `https://<production-host>/auth/callback` URL under **Redirect URLs**. Add
   `http://localhost:3000/auth/callback` there only for local development. Set
   Vercel's `NEXT_PUBLIC_SITE_URL` to the same canonical production origin
   without a trailing slash, then redeploy the frontend; the checked-in local
   example uses `http://localhost:3000`. Production Google sign-in fails
   explicitly if this variable is missing instead of silently redirecting to a
   development origin. The frontend uses PKCE for OAuth callbacks. After a
   first Google sign-in, accounts remain pending until the CEO assigns at least
   one role in CEO Cockpit.

   For Supabase email invitations, set the **Invite user** email template link
   to the app's invitation callback so invitees can set their password instead
   of landing on the public homepage:

   ```html
   <a href="{{ .SiteURL }}/auth/callback?flow=invite&amp;token_hash={{ .TokenHash }}&amp;type=invite">Accept invitation</a>
   ```

   For password recovery, set the **Reset password** email template link to:

   ```html
   <a href="{{ .SiteURL }}/auth/callback?flow=recovery&amp;token_hash={{ .TokenHash }}&amp;type=recovery">Reset password</a>
   ```

   Keep the Supabase Site URL set to the frontend origin. In Authentication →
   URL Configuration, allow the production callback
   `https://<production-host>/auth/callback?flow=recovery` and the local
   development callback `http://localhost:3000/auth/callback?flow=recovery`.
   Configure a production SMTP provider and appropriate Auth email rate limits
   before inviting real users; Supabase's default email service is intended for
   development/testing. Set Supabase Auth's minimum password length to 12 to
   match the invitation and password-reset forms.

   Create accounts through Supabase Authentication → Users → **Invite user**;
   never insert directly into `auth.users` or put passwords in SQL. The invitee
   verifies the link and sets their initial password in ENY OS. The account
   remains pending until the CEO assigns a role in CEO Cockpit → Accounts and
   role approvals. They can later use **Forgot password?** on the sign-in page
   to request a recovery email and choose a new password. Expired or revoked
   links must be resent.

   To make sure the CEO has access to role assignment, run
   `supabase/prepare_ceo_user_management.sql` after `0001_init_rbac.sql` (and
   apply `0042_ceo_user_management.sql` if using the ordered migrations). This
   only grants the `users:manage` permission to the existing CEO role; it does
   not create users or assign anyone a department role.

   No new Render environment variable is required: the backend already requires
   `SUPABASE_URL` and the server-only `SUPABASE_SERVICE_ROLE_KEY` in
   `backend/.env.example`; ensure both are set on the Render backend service.
   Never put the service-role key in frontend/`NEXT_PUBLIC_*` variables. The
   frontend continues to use `NEXT_PUBLIC_SUPABASE_URL`,
   `NEXT_PUBLIC_SUPABASE_ANON_KEY`, and `NEXT_PUBLIC_API_URL`.

   To enable the shared Canva Connect account, apply the next unapplied
   migrations `0039_design_system_document_provider.sql`,
   `0040_shared_canva_connection.sql`, and
   `0041_canva_oauth_return_url.sql` in order. Set
   `CANVA_CLIENT_ID`, `CANVA_CLIENT_SECRET`, `CANVA_TOKEN_ENCRYPTION_KEY`,
   `CANVA_REDIRECT_URI`, and `CANVA_OAUTH_SCOPES` in the backend Render
   environment. `CANVA_REDIRECT_URI` must point to the backend, not the Vercel
   frontend root. Register the exact callback URL in Canva Developers; the
   suggested Render callback is
   `https://eny-consulting-backend.onrender.com/api/v1/canva/oauth/callback`.
   Canva must return first to the backend callback above so FastAPI can exchange
   and save the tokens. FastAPI then returns the popup to
   `/canva/oauth-complete` on the approved frontend origin; the opener refreshes
   `/canva/status` and remains on `/dashboard/videographer`.
   The API checks this origin against `BACKEND_CORS_ORIGINS`, `ALLOWED_ORIGINS`,
   or `CORS_ORIGIN_REGEX`; include the deployed frontend origin there.
   `CANVA_POST_CONNECT_REDIRECT` remains a fallback for OAuth states created
   before this return URL change.
   Generate `CANVA_TOKEN_ENCRYPTION_KEY` using Fernet and preserve it across
   deployments, since changing it makes stored tokens undecryptable. Tokens are
   encrypted in a single shared database connection row and are never returned
   by the browser-facing API.

3. Seed test users, one per role:

       python scripts/seed_dev_data.py

4. Frontend: `cd frontend && cp .env.local.example .env.local`, then:

       npm install
       npm run dev

5. Log in at `/login` as any seeded user (password: `EnyTest!2026`) and
   confirm the dashboard nav and `/dashboard/leads` behave differently by role.

6. n8n (only needed from Phase 3 onward): `docker compose up n8n`

   For a Render-hosted n8n service, add the environment variable
   `N8N_PROXY_HOPS=1` and redeploy. Render terminates the public proxy and
   forwards `X-Forwarded-For`; this setting lets n8n and express-rate-limit
   trust that single proxy hop.

   The shared Google Calendar & Tasks workspace uses a platform-wide OAuth
   connection. Apply `supabase/migrations/0056_shared_google_calendar_oauth.sql`
   to create its encrypted token storage and RBAC grants. In Google Cloud
   Console, create a Web application OAuth client and register the backend
   callback URL as an authorized redirect URI:
   `https://eny-os.onrender.com/api/v1/calendar/oauth/callback`.
   Enable the Google Calendar API and Google Tasks API in that Cloud project.
   Configure `GOOGLE_OAUTH_CLIENT_ID`, `GOOGLE_OAUTH_CLIENT_SECRET`,
   `GOOGLE_CALENDAR_REDIRECT_URI`, and `GOOGLE_TOKEN_ENCRYPTION_KEY` in the
   backend's Render environment. Generate the encryption key with
   `python -c 'from cryptography.fernet import Fernet; print(Fernet.generate_key().decode())'`
   and keep the same key across deployments; changing it makes stored tokens
   unreadable. Do not configure or use a static Google refresh token. After
   deploying the migration and backend, a CEO can connect or disconnect the
   shared organization account from Calendar & Tasks. The OAuth grant is
   read-only for Calendar events and Google Tasks, preserving the existing
   workspace behavior. Calendar reads remain available only to the CEO,
   Executive Assistant, Marketing, and Marketing Lead roles. For a Google
   OAuth consent screen in External/Testing mode, refresh tokens expire after
   seven days; publish the consent screen for production, or use an Internal
   app when the Google Workspace account policy allows it.

   For GHL lead intake, apply the unapplied migrations
   `supabase/migrations/0043_sales_lead_intake.sql` and
   `supabase/migrations/0055_ghl_contact_sync_state.sql`. Set
   `GHL_INBOUND_WEBHOOK_TOKEN` in the backend environment to a long random
   secret. Configure GHL's contact-created webhook to POST to
   `/api/v1/enrollment/ghl-webhook` with that value in the
   `X-GHL-Webhook-Token` header. The platform queues each contact once for
   human batch review; it does not score or message leads on arrival.

   Lead browsing and cohort pulls use GHL cursor pagination and continue in
   bounded pages, so they do not depend on the full-inventory cap.
   `GHL_CONTACT_MAX_PAGES` remains 20 for older full-inventory reports;
   `GHL_CONTACT_PAGE_SCAN_LIMIT=5` bounds GHL pages scanned per lead-list,
   preview, or cohort-pull request. The Sales & Enrollment lead workspace
   supports refreshing the live GHL view and previewing/pulling a
   source/date-filtered cohort into the ID-only review queue.

   For scheduled recovery of missed contact-created webhooks, set
   `GHL_SYNC_CRON_TOKEN` to the same long random secret on both the backend
   and the `eny-ghl-contact-reconciliation` Render Cron service. Set that
   service's `GHL_SYNC_API_URL` to the backend's public
   `/api/v1/enrollment/ghl-reconcile` URL. The cron runs every 10 minutes,
   resumes its saved GHL cursor, and queues only contacts created or updated
   within `GHL_SYNC_LOOKBACK_DAYS` (default 7). It scans
   `GHL_SYNC_PAGES_PER_RUN` pages per invocation (default 5), deduplicates by
   GHL contact ID, and never scores or messages contacts. The first scan may
   queue recent contacts that predate deployment; review them before scoring.

   The AI Desk approval step creates a batch only; a team member must then
   explicitly execute it to score leads. Scoring uses Claude at temperature 0
   with intent (40%), offer fit (30%), and engagement (30%); missing evidence
   scores zero. The platform calculates the weighted score and categories:
   hot >= 85, warm >= 70, follow-up >= 50, otherwise cold. A hot-lead alert
   appears in Sales & Enrollment operations. "Notify Sales & Enrollment"
   creates an internal alert and a GHL queue tag; it does not send email/text
   or mark the lead contacted. Staff must record actual outreach in the UI.
   If the old ENY-ENROLLMENT-FOLLOW-UP workflow was imported in n8n, deactivate
   it; the API no longer invokes it.

   For the Sales and Enrollment lead-assignment dashboard, apply
   `supabase/migrations/0052_sales_enrollment_lead_assignment.sql` and then
   `supabase/migrations/0053_ghl_lead_assignments.sql` to the production
   Supabase database before deploying the corresponding backend. Migration
   0052 adds the nullable `assigned_department` column used by the backend
   model and provisions department-lead assignment permissions. Migration
   0053 creates the GHL contact-assignment table used by the lead inventory.
   If Render logs `column batch_execution_results.assigned_department does
   not exist`, migration 0052 is missing from that database: apply the pending
   migrations in order, then retry the request. Do not remove the model field
   or skip the migration; assignment filtering and leadership controls depend
   on this schema.

   To enable Google Chat notifications and the Sales & Enrollment platform
   alert inbox, apply `supabase/migrations/0054_sales_alert_inbox.sql` after
   migration 0053. Create an incoming webhook in the intended Google Chat
   space, then set `GOOGLE_CHAT_SALES_WEBHOOK_URL` as a backend-only Render
   environment secret. Never place the webhook URL in frontend settings or
   source control. When unset, the platform inbox still works and the action
   explicitly reports that Google Chat is not configured. The inbox supports
   per-user read and dismiss state; dismissing an alert does not delete the
   shared operational record. The inbox's AI summary uses Claude to report
   exact alert, unread, and critical counts from ENY OS plus recent alert
   messages; it does not read Google Chat history.

   The role-aware AI Desk features require migrations `0045` through `0050` to
   be applied in order. Claude chat receives only the signed-in user's
   permission-scoped CRM and platform context. Per-user preferences are stored
   separately; signed-in identity and roles come from the authenticated
   account. Creative assessment can accept JPEG, PNG, or WebP images up to
   5 MB; submitted images are sent to Anthropic for analysis but are not
   persisted by ENY. Workflow proposals are limited to approved draft/review
   workflows and require a workflow owner or CEO to approve before execution;
   publishing workflows are excluded.

## Production security and DDoS hardening

Apply `supabase/migrations/0051_security_rls.sql` after the existing migrations.
It enables RLS on the RBAC tables, allows authenticated users to read only
permitted reference data and their own role assignments, and prevents
client-side role changes. Verify it in a non-production Supabase project
before applying it to production.

For Sales and Enrollment lead ownership, apply the next unapplied migrations
`0052_sales_enrollment_lead_assignment.sql` and
`0053_ghl_lead_assignments.sql` in order before deploying the matching
application code. The CEO can grant `sales_lead` or `enrollment_lead` from
Cockpit → Access management. Team leads can assign and reassign contacts only
within their department; the CEO can manage both. GHL remains the contact
source of truth, while ENY stores assignment metadata and audit events.

The backend now disables its interactive API documentation when
`ENVIRONMENT=production`, caps request bodies and in-flight requests per
process, and emits basic security headers. The 251 MiB body cap preserves the
configured 250 MiB video upload path; lower it if that upload capability is
not needed. These application controls do **not** stop volumetric DDoS attacks
and concurrency limits are per process, not global.

For edge protection, put the API on a custom domain behind Cloudflare (or an
equivalent provider) and enable its managed DDoS/WAF protections. Configure
edge rate limits for authentication, agent/workflow triggers, and upload/API
routes; tune thresholds using normal traffic before enforcing them. Ensure
attack traffic cannot bypass the edge to reach the Render origin. If the
origin cannot be network-restricted, set a random `EDGE_SHARED_SECRET` on
Render and configure the edge to overwrite `X-ENY-Edge-Token` with the same
secret on forwarded requests. `/health` remains available for Render health
checks. The shared-header check blocks direct application requests but is not
a substitute for origin network restrictions against bandwidth exhaustion.

Set `ENVIRONMENT=production` in Render (also declared in `render.yaml`), keep
`CORS_ORIGIN_REGEX` empty, and set `BACKEND_CORS_ORIGINS` to exact frontend
origins. Do not enable `EDGE_SHARED_SECRET` until the edge header transform is
configured and verified. The security workflow runs dependency and secret
scans; resolve any findings it reports before deployment. Rotate any credential
that was ever committed in a sample/config file, and remove it from Git history
as a separate coordinated repository operation.
    
# SI6 Owner Authentication — development setup

Status: code foundation only; do not enable on main or assume security has been tested.

1. Create a dedicated project in the Supabase dashboard. Choose a free plan if available. Store the database password securely outside GitHub and chat. Do not use a production database or paste secret keys.
2. Under Authentication configuration, disable new user signup and anonymous sign-ins; keep email/password as the only needed provider. In Authentication > Users create the sole owner manually with a strong unique password and confirmed email. The email is stored only in the trusted Auth service and the SI6_OWNER_EMAIL Edge Function secret, not in public frontend configuration. No public signup UI exists. Require at least 16 characters, preferably randomly generated, and review server-side Auth rate limits. A password already disclosed in a chat or other record must be rotated before production. Never put it in this repository or send it in chat.
3. Run supabase/migrations/001_si6_single_owner.sql once in the SQL Editor of the new dedicated project. It is transactional and starts with no permitted owner. Do not rerun after success.
4. In the SQL Editor only, bind the owner. Copy the real UUID from the Authentication Users page and substitute it for the placeholder below. Never commit the actual UUID or personal email in this public repository.
   ```sql
   insert into si6_private.owner_account (singleton, owner_id)
   values (true, 'REPLACE_WITH_OWNER_UUID'::uuid);
   ```
   Keep si6_private outside the Data API exposed schemas. public must be exposed for the si6 tables and RPC. Do not grant anonymous access or change RLS.
5. Run supabase/tests/001_owner_access.sql in SQL Editor. This simulates guest, owner and a non-owner at database role level, including rating storage and permission checks, with rollback. No second Auth account is necessary. Review errors before proceeding.
6. After SQL acceptance, deploy supabase/functions/si6-login/index.ts as the Edge Function named si6-login. In Edge Function Secrets, set SI6_OWNER_EMAIL to the actual Auth user email and SI6_PUBLISHABLE_KEY to the project's modern publishable key. SUPABASE_URL is supplied by the runtime. Do not put the password in a secret or in code. Disable gateway JWT verification ONLY for this login function, since it must accept unauthenticated login attempts. The handler authenticates every login through Auth and checks si6_is_owner with the resulting user token; it never uses a service-role key or returns user metadata/refresh tokens. Restrict browser origins to the existing GitHub Pages origin and local test origins; CORS is not authentication. Check Auth token endpoint rate limits and actual 429 behavior before release; the gateway may share upstream IP buckets, so rate limiting is not a guarantee against all abuse. Keep the other functions and database authorization unchanged. Configure owner/config.json with only the hosted project URL and modern sb_publishable_ key. These are public values, not passwords. Set enabled to true only when ready to test. Do NOT use an sb_secret_ key, a service_role key, database password, PAT, or an administrator credential. Do not paste a screenshot showing secrets.
7. Serve a local checkout of si6-dev over localhost (e.g. python -m http.server 8000) or a private preview. Do not publish main or switch GitHub Pages to a development branch. Test actual password-only owner login, incorrect password, rate-limit behavior, disabled signup, RPC without a user token, direct table requests without user token, rating insert/read/update/delete when Annotation UI is available, expiry and logout. Anonymous requests must be denied even outside UI. Database simulations do not substitute for actual HTTPS testing. Do not expose JWTs in logs.
8. Authentication uses the password-only Edge Function gateway, direct Data API requests with the issued user token, strict project-origin and publishable-key checks, and a server-side owner RPC. The actual login identity is not public; the authorized user's JWT may contain their own identity. Tokens are in memory only; reload and expiry require login again. No username field, silent refresh, persistent auth tokens, signup, or automated recovery UI in this initial implementation. Account recovery is performed in the trusted Supabase dashboard until a tested recovery flow is added. Use MFA on the Supabase administrator account. Access tokens can remain valid until their expiry even after logout; keep a reasonably short JWT expiry. Do not consider a hidden frontend to be access control.
9. Private records remain in Supabase; all GitHub branches, including si6-dev, are publicly readable. Do not merge into main until actual authentication, authorization, annotation and production workflow integration are tested. Work receives no private DB credential by default.

Official references:
- https://supabase.com/docs/guides/auth/passwords
- https://supabase.com/docs/guides/auth/general-configuration
- https://supabase.com/docs/guides/database/postgres/row-level-security
- https://supabase.com/docs/guides/getting-started/api-keys
- https://supabase.com/docs/guides/auth/signout

Edge Function references:
- https://supabase.com/docs/guides/functions/quickstart-dashboard
- https://supabase.com/docs/guides/functions/secrets
- https://supabase.com/docs/guides/functions/auth
- https://supabase.com/docs/guides/auth/rate-limits

## DEV-018 annotation preview (development only)

After migration 001 has been applied and the sole owner bound, migration `supabase/migrations/002_si6_issue_assessments.sql` adds the issue assessment table and a separate weekly-eligible evaluation field on article assessments. Apply 002 once to the dedicated development project after verifying the target; do not rerun 001 or replace the owner binding. Run `supabase/tests/002_issue_assessment_access.sql` afterward; it uses a synthetic date/ID and rolls back. This is a database-role test, not live HTTPS acceptance. No real notes or ratings before credential hygiene and live access tests.

The owner page now uses a same-origin JavaScript module. Serve through HTTP(S) with JavaScript MIME types, not file://. Keep the committed owner/config.json disabled. A configured local preview may select 05 and use a synthetic evaluation to test save/readback, clearing, deletion, archive date selection, and logout. Existing HTML-only reports support issue-level evaluation; article-level controls require a compatible validated structured bundle. Private notes are distinct from evaluation eligible for future weekly analysis. Browser requests use the owner access token and explicit table allowlist; no persistent storage or private export without a user action. Hosted migration, live PostgREST requests, expiry/rate limits and weekly machine access are separate acceptance steps. No production task or database credentials are changed by this code.

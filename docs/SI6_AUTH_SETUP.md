# SI6 Owner Authentication — development setup

Status: code foundation only; do not enable on main or assume security has been tested.

1. Create a dedicated project in the Supabase dashboard. Choose a free plan if available. Store the database password securely outside GitHub and chat. Do not use a production database or paste secret keys.
2. Under Authentication configuration, disable new user signup and anonymous sign-ins; keep email/password as the only needed provider. In Authentication > Users create the sole owner manually with a strong unique password and confirmed email. No public signup UI exists.
3. Run supabase/migrations/001_si6_single_owner.sql once in the SQL Editor of the new dedicated project. It is transactional and starts with no permitted owner. Do not rerun after success.
4. In the SQL Editor only, bind the owner. Copy the real UUID from the Authentication Users page and substitute it for the placeholder below. Never commit the actual UUID or email in this public repository.
   ```sql
   insert into si6_private.owner_account (singleton, owner_id)
   values (true, 'REPLACE_WITH_OWNER_UUID'::uuid);
   ```
   Keep si6_private outside the Data API exposed schemas. public must be exposed for the si6 tables and RPC. Do not grant anonymous access or change RLS.
5. Run supabase/tests/001_owner_access.sql in SQL Editor. This simulates guest, owner and a non-owner at database role level, including rating storage and permission checks, with rollback. No second Auth account is necessary. Review errors before proceeding.
6. Only after those checks, configure owner/config.json on the development branch with the hosted project URL and modern sb_publishable_ key. They are public configuration, not passwords. Set enabled to true only when ready to test. Do NOT use an sb_secret_ key, a service_role key, database password, PAT, or an administrator credential. Do not paste a screenshot showing secrets.
7. Serve a local checkout of si6-dev over localhost (e.g. python -m http.server 8000) or a private preview. Do not publish main or switch GitHub Pages to a development branch. Test actual owner login, incorrect password, disabled signup, RPC without a user token, direct table requests without user token, rating insert/read/update/delete when Annotation UI is available, expiry and logout. Anonymous requests must be denied even outside UI. Database simulations do not substitute for actual HTTPS testing. Do not expose JWTs in logs.
8. Authentication uses direct Supabase Auth/Data API requests, strict project-origin and publishable-key checks, and a server-side owner RPC. Tokens are in memory only; reload and expiry require login again. No silent refresh, persistent auth tokens, signup, or automated recovery UI in this initial implementation. Account recovery is performed in the trusted Supabase dashboard until a tested recovery flow is added. Use MFA on the Supabase administrator account. Access tokens can remain valid until their expiry even after logout; keep a reasonably short JWT expiry. Do not consider a hidden frontend to be access control.
9. Private records remain in Supabase; all GitHub branches, including si6-dev, are publicly readable. Do not merge into main until actual authentication, authorization, annotation and production workflow integration are tested. Work receives no private DB credential by default.

Official references:
- https://supabase.com/docs/guides/auth/passwords
- https://supabase.com/docs/guides/auth/general-configuration
- https://supabase.com/docs/guides/database/postgres/row-level-security
- https://supabase.com/docs/guides/getting-started/api-keys
- https://supabase.com/docs/guides/auth/signout

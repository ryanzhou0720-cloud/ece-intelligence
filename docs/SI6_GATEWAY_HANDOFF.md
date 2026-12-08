# DEV-021E — Existing private Gateway handoff (development only)

Purpose: connect the existing owner-private SI6 Gateway Test Site to the existing SI6 Supabase project and the two already-bound machine accounts. Do not create a new Site, account, database, provider, paid API, or scheduled task. Do not change main, production instructions, adaptation pause or hosted schema as part of this Site edit.

## 1. Reuse and secure configuration

Use the existing Site's server-side runtime and authenticated caller check from DEV-020L. Retain both synthetic tools and existing private owner-only access. Reuse the dependency-free machine client at `scripts/si6-machine-client.mjs` in the public si6-dev source revision `8f060bffddc13a3def2ece950f7b155b39240c82`. Use the existing allowlisted Supabase HTTPS origin and modern publishable key, and separate weekly/daily Auth credentials injected solely through trusted server-side Secrets. If the required entries are already configured, reuse them. If missing, identify only the missing binding names and open the existing secure Secrets configuration if supported. Never request values in chat, print them, commit them, transfer them to client-side code, or use owner/admin/service_role credentials. Do not expose access or refresh tokens, request headers, environment values, or remote error bodies.

The Site must reject anonymous and unauthorized callers through its actual authenticated caller boundary; do not trust caller identity or requested scope supplied by a model/tool argument. The two machine account credentials are selected by the fixed server-side handler, not by the caller. Close short-lived sessions after each call. No arbitrary HTTP, SQL, RPC name, URL, credential, or scope parameter. No persistent Site storage, telemetry or logging of private payloads. Never publish user data on a public route. Preserve existing origin restriction, timeout, response bounds and fail-closed behavior.

## 2. Fixed tool mapping

Implement explicit MCP schemas for exactly these existing scoped RPC operations (names can be identical). Reject unknown fields; enforce bounded arrays and exact types. The database retains authoritative validation. No generic RPC dispatcher is exposed as an MCP tool.

| RPC | Fixed account | Arguments |
|---|---|---|
| si6_machine_weekly_begin | weekly | p_week: Monday ISO date |
| si6_machine_weekly_input | weekly | p_run: UUID; p_issue_dates: max 7 ISO dates; p_article_ids: max 70 canonical public article IDs |
| si6_machine_weekly_publish | weekly | p_run: UUID; p_result: validated weekly result; p_ack: max 200 distinct UUIDs |
| si6_machine_weekly_skip | weekly | p_run: UUID |
| si6_machine_weekly_abandon | weekly | p_run: UUID |
| si6_machine_weekly_review_begin | weekly | p_week: Monday ISO date |
| si6_machine_weekly_finalize | weekly | p_run: UUID; p_result: null for no-response reuse or validated weekly result for revision; p_ack: max 200 distinct UUIDs |
| si6_machine_daily_policy | daily | p_date: ISO date |

The result contract is defined by `scripts/weekly-feedback.mjs`, `scripts/weekly-runner.mjs`, migration 006 and candidate migration 007. Use a single six-field typed policy snapshot, max four distinct topics, max ten private adjustment explanations, no historical prompt concatenation. Weekly output may return private business data only to the authorized weekly workflow; daily RPC returns only the six typed fields. Do not alter the source/evidence/selection/security rules. Do not allow the daily RPC to return raw feedback, history, account information, or text explanations. The task runner independently validates public archive context and acknowledgements before publishing.

Note: server-side weekly/daily credential mapping isolates database interfaces; because the existing Site uses the owner's authenticated ChatGPT identity, it does not by itself prove that two scheduled ChatGPT tasks have independently restricted MCP-tool discovery. Verify task-level capability restrictions if available; do not claim separate task identities based on prompts alone. If there is no verified task-level restriction, stop at this gate and report the actual limit. No administrator plugin as unattended fallback.

## 3. Safe acceptance in the currently paused development state

Migration 007 has passed isolated PostgreSQL tests but is NOT yet installed in the hosted project. New 007 RPCs are not expected to succeed until separately authorized deployment. Do not attempt real publication, activate adaptation, create an account, or read real feedback during Site preflight.

Add a bounded, authenticated diagnostic mode/tool that returns status booleans only and uses fixed test calls. Check configuration presence without revealing values, actual HTTPS login for each machine account, the daily allowed neutral-policy read while paused, the weekly interface's paused rejection, anonymous denial and actual opposite-scope rejection at the database layer. A client-side allowlist rejection alone does not establish database-side denial. Use safe fixed test dates, no real feedback retrieval, no writes. For cross-scope tests, use a server-only fixed negative test against the opposite RPC with the actual respective access token; never expose such a generic test route to callers. Distinguish not-yet-deployed RPCs, missing bindings, paused rejection, and authorization failures. No secrets, response bodies, IDs or raw feedback in diagnostic output. The existing synthetic probes must continue working.

Deploy ONLY to the existing owner-private Site if the required secure runtime and permissions are available. Report actual test results and exact changed Site files/revision, not secret values. If required credentials or secure authorization are missing, report a single minimal owner-side action, not another platform investigation. Do not modify the hosted database or formal scheduled tasks. Production enablement requires explicit owner approval and actual end-to-end validation.

## 4. DEV-021I hosted window deployment and integration checkpoint (2026-12-08)

This section supersedes the migration availability assumptions in section 3: 007 and 008 have now been deployed to the existing dedicated hosted project. Adaptation remains paused, both existing machine credentials are configured and real HTTPS authentication and cross-scope rejection have passed. Reuse all existing secrets and the private Site; do not ask the owner to reconfigure credentials. 008 enforces proposal access on the effective week's preceding Sunday 21:00–24:00, review access Monday 09:00–10:00, Toronto time, using the database clock and stored effective week. All seven weekly machine RPCs are guarded; daily read is unchanged. While paused, pause rejection precedes time rejection. Do not change the clock, pause, machine bindings or use live feedback to demonstrate a synthetic cycle.

Current deployed Site exposes three diagnostic/synthetic tools only. No Site source editing/deployment tool was available in the development conversation. Before releasing the eight fixed business tools, obtain explicit acceptance of the shared authenticated ChatGPT application principal if independent task identities cannot be enforced. Clock windows mitigate unauthorized task access but cannot distinguish two owner-authorized tasks in the same window. Do not claim they do. Keep daily output restricted to the six typed fields, and weekly raw input private; the weekly workflow must not use public publication/email tools. Do not change global app permissions. Actual scheduled private output isolation, valid policy consumption, owner UI and failure/retry behavior remain acceptance gates; existing synthetic probes are not business writeback.

If a Site update is required, use the existing Site's own editor context and existing configured environment. Implement only necessary adapter compatibility with 008 and the bounded strategy snapshot from DEV-021G. No new Site, environment, account, fee or deployment platform. Keep business tools gated while paused until the security decision and acceptance authorization are documented. Report exact live/draft state and actual tool results, not inferred capability.

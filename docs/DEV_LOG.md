# SI6 Development Log / 矽情六处开发日志

Version: V4.0-dev | Dates: America/Toronto | Development branch: `si6-dev` | Production: `main`

This is a public, append-only engineering log. Do not include passwords, private database identifiers, secrets, personal annotations, career plans or internal review data. Record implementation status and evidence, not confidential content.

## Current checkpoint — 2026-12-07

- Baseline: development branch was 24 commits ahead of main and 0 behind before this log was added; 13 changed files. Main baseline: `241fad1bdae258be4f1f9dc6497d79f510ae614a`.
- Foundation, editorial selection and authentication scaffolding committed; production integration and live security verification pending.
- Next action: configure the sole owner authentication provider, deploy the database migration, run the SQL acceptance tests, then test real HTTPS authentication and unauthorized requests. Do not enable production private access before passing these checks.

## 2026-12-07 — DEV-001: Foundation and public/private boundaries

**Implemented:** dedicated development branch, public portal with six department entrances, stable public data schema and documented interfaces. Public departments: Intelligence, Technology Radar, Knowledge Graph. Restricted departments: Prediction & Career, Annotation, Strategic Review. Single-owner design; no public registration. Academic radar and RAG excluded from current scope.

**Evidence:** [data contract](SI6_DATA_CONTRACT.md), [public schema](../schemas/public-daily-v1.schema.json), [portal](../index.html). Original archive logic retained according to prior checks. Full browser acceptance not yet completed.

## 2026-12-07 — DEV-002: Authentication and private storage

**Implemented:** password-only frontend using fixed owner identity, server authentication and database owner authorization; private tables for annotations, bookmarks, watchlists, predictions, prediction updates, career insights and reviews. Original predictions and updates have append-only browser privileges. Default configuration disables login until setup.

**Evidence:** [auth setup](SI6_AUTH_SETUP.md), [migration](../supabase/migrations/001_si6_single_owner.sql), [SQL tests](../supabase/tests/001_owner_access.sql), [frontend auth](../assets/owner-auth.js). Prior mocked frontend tests reported 7/7 passing; not a live backend or penetration test.

**Pending:** provision owner, apply migration, validate real API denial for anonymous and unauthorized identities, confirm real login/logout and session expiry. Private content must remain outside public Git branches. Use a strong unique password set directly in the trusted authentication dashboard.

## 2026-12-07 — DEV-003: Editorial ranking and brand

**Implemented:** three equal-weight editorial scores (engineering innovation, architecture impact, data completeness, each 1–10), unrounded average >= 7.5, unique-event global Top 10. Categories are descriptive, not quotas. Never pad an issue. Personal optional 1–5 annotation ratings are separate.

**Evidence:** [policy](SI6_EDITORIAL_POLICY.md), [selection code](../scripts/select-intelligence.mjs), [tests](../tests/select-intelligence.test.mjs). Prior execution of checked-in selection functions and ten synthetic cases reported 10/10 passing; CLI file I/O and actual Work integration not yet exercised. Updated logo asset at [logo](../assets/si6-logo.svg); visual browser verification pending.

## Release gates

- V3 scheduled end-to-end delivery verification.
- Browser compatibility and historical archive preservation.
- Actual backend authorization and authentication acceptance.
- Reconcile latest main changes before merging; preserve all reports and manifest entries.
- Integrate and run the editorial selector in production before claiming the live pipeline enforces Top 10.
- Owner approval before publishing the development version.

## Remaining milestones

1. Complete authentication setup and security acceptance.
2. Implement optional independent ratings, annotations and bookmarks.
3. Implement immutable prediction ledger and career implications.
4. Implement evidence-based Technology Radar and Knowledge Graph.
5. Implement monthly and annual reviews.
6. Integrate production pipeline; perform release and rollback checks.

## Logging convention

Append a new entry for each meaningful change. Format:

- Date / entry ID / phase
- Objective and decisions (including assumptions)
- Files and commit SHAs
- Tests actually executed, results, and scope
- Known limitations / blockers
- Next action and production impact

Keep public engineering logs separate from private operational diagnostics and personal information. Never record secrets. Do not claim a deployment or test succeeded without evidence. Read this log, the data contract, and the current branch diff at the start of a new development/support session. Preserve previous entries; append corrections rather than rewriting history.

## 2026-12-07 — DEV-004: Database role acceptance and private identity gateway

**Objective:** complete database setup and retain password-only login without a public owner email. Owner reported successful schema migration, owner binding and execution of the database role-simulation acceptance script. Reported output: "SI6 simulated owner / guest / non-owner checks passed; transaction rolled back". This is user-reported execution in the hosted SQL Editor, not an independently observed HTTP test. No identifiers or credentials recorded.

**Changes and commit SHAs:**
- `supabase/functions/si6-login/index.ts`: f95ea0372e53ffa762919207bd836584351de9f7, bc2dd28671644900c328b507e2f8c5e94a1af1c5 — password-only server gateway with owner RPC, bounded input, generic errors and no admin key.
- `assets/owner-auth.js`: 72f74015d8b7e8fde364cb7a932dbd40f878f873 — use login gateway; keep database owner check.
- `owner/config.json`: 5143a95364167286429a2852387a68559e7703ae — remove public login identifier; remain disabled.
- `docs/SI6_AUTH_SETUP.md`: 5add532730566b883e7fd18978ecc222f30367ae — gateway setup and release checks.

**Tests actually run:** 10/10 simulated gateway cases passed (successful owner authentication, wrong password, upstream rate-limit response, non-owner, missing secret, malformed payload, disallowed origin, preflight, disallowed method, oversized body). Frontend JS syntax check passed; config and frontend no longer contain fixed login identifier. Test harness used simulated Deno/fetch/HTTP objects, not a deployed Edge Function; Deno type checking and live HTTPS tests still pending.

**Limitations:** gateway not deployed, browser login disabled; upstream shared rate-limit behavior needs verification. CORS is not access control. Auth and RLS must enforce private access even with direct HTTP requests. No actual private records or passwords added to GitHub.

**Next:** deploy the gateway via the Supabase dashboard, configure server-side secrets privately, verify real login, rejection and session behavior. Continue Annotation after security acceptance. Main and scheduled production task were not changed.

## 2026-12-07 — DEV-005: Hosted authentication fault isolation

**Evidence:** owner provided dashboard deployment success for si6-login, custom environment-variable names, gateway HTTP 401 with generic login rejection, and Auth logs with invalid login credentials. Following password maintenance, owner reported three positive database diagnostics (stored hash comparison, confirmed email, owner match) and successful direct HTTPS Auth password login from a local client. These are user-reported hosted test results, not independently replayed by the assistant. No credentials or identifying values recorded.

**Decision:** preserve the existing owner and schema; stop password resets. Compare the Edge Function through the same local HTTP client before changing gateway code. Dashboard testing versus actual client behavior and runtime secret values remain to be isolated. The direct Auth result does not prove gateway authorization or browser acceptance. Prior local administrator reset request was rejected by the provider's secret-key protection; recommend revocation/rotation of the affected key after checking dependencies. No production secrets or private content should be used until credential hygiene and live security gates pass.

**Files:** log only; gateway implementation unchanged from bc2dd28671644900c328b507e2f8c5e94a1af1c5. Main and scheduled production task unchanged.

## 2026-12-07 — DEV-006: Gateway diagnostics revision

**Evidence:** owner reported direct Auth success but local gateway HTTP 401. Local SHA-256 comparison matched the earlier displayed custom public-key digest; this does not establish current runtime secret values. Root cause remains unconfirmed.

**Change:** `supabase/functions/si6-login/index.ts` commit cfdc9171fe37ef1c6531ca3e2d162639c2db9512 uses the platform's default publishable key with existing custom-key fallback, normalizes configuration whitespace, marks responses with version 2, and adds stage-specific failures and allowlisted upstream error-code logging. No credentials, raw upstream response, or identity are logged. Existing owner RPC and RLS remain mandatory.

**Tests:** 7/7 simulated handler cases passed (success, Auth failure, owner failure, rate limit, custom-key fallback, missing configuration, invalid body). JS syntax passed; real Deno deployment and HTTPS acceptance pending. No claim that the 401 has been resolved.

**Next:** redeploy the existing function using the revision, confirm legacy JWT verification remains disabled for this function, then observe response stage or version marker. No new project or credential required. Main and scheduled task unchanged.

## 2026-12-07 — DEV-007: Hosted gateway positive authentication

**Evidence:** owner supplied a dashboard screenshot after redeploying the revised login function showing HTTP 200, issuance of an access token and 3600-second expiry. The checked-in function returns success only after upstream Auth and the owner RPC succeed. This is screenshot-supported hosted positive-path acceptance, not independently replayed by the assistant. The earlier 401 no longer occurs on the demonstrated path; the exact root cause was not isolated because the revision changed multiple configuration-handling behaviors.

**Files:** documentation only in this milestone; gateway revision cfdc9171fe37ef1c6531ca3e2d162639c2db9512. No credentials, token contents, or owner identifiers recorded.

**Remaining:** configure development frontend with public connection parameters only; test real browser login, wrong-password rejection, unauthenticated direct API access, logout, expiry and rate limits. Rotate exposed development password before storing sensitive records and address previously flagged administrator key. Do not merge main or change production automation before owner approval and acceptance.

## 2026-12-07 — DEV-008: Department-specific browser preview

**Decision:** all three restricted links use one password gate and the same owner authorization, with a distinct selected department workspace after authentication. Business content is not implemented yet. Keep the committed configuration disabled and inject only the public URL and publishable key into a local preview copy; no personal login identifier or password in GitHub. No production deployment.

**Changes:** `owner/index.html` 296a421fc034e96d125009cc3471085b03d2aa1c; `assets/owner-auth.js` 67d61f92c38a2bb1fdc954f1599c8ff5768b34d4.

**Tests actually run:** 8/8 simulated frontend cases passed: three selected departments, wrong password, non-owner, disabled configuration, logout and expiry. Static checks confirmed all three home links and the required workspace DOM IDs. JS syntax passed. Mocked DOM/network/clock; browser/CORS and real negative HTTP tests not performed. Public-key screenshot transcription matched the previously displayed SHA-256 digest locally; no key or digest recorded here.

**Next:** run local preview with the public connection configuration and no private records; verify real browser behavior before implementing annotation and other business functions. Resolve exposed development credential and administrator key hygiene before private data or release. Main and production automation unchanged.

## 2026-12-07 — DEV-009: Public and owner department grouping

**Objective:** owner requested public departments on the first row and locked departments on the second row after showing a successful local homepage render. Preserve stable department numbers and all existing routes. Top navigation follows the same grouping order. Separate semantic groups have concise labels and responsive single-column layout on narrow screens.

**Changes:** `index.html` commit 88c331dee6f9f8a16122a769d0e35f99b558b449.

**Tests actually run:** static checks passed for exactly two groups of three links, expected ordering, unchanged original link markup and unchanged archive JavaScript. Homepage render before this layout change supported by owner screenshot; revised browser appearance and real private login not yet verified. No authentication code, configuration, report files, production branch or scheduled task changed.

**Next:** refresh local preview with updated homepage; test real password gate for all three restricted entrances and logout. Keep private data empty until release security checks pass.

## 2026-12-07 — DEV-010: Sequential department renumbering

**Decision:** owner clarified numbering must follow the two rows sequentially. Supersedes DEV-009's decision to retain original display numbers. New mapping: 01 Intelligence, 02 Technology Radar, 03 Knowledge Graph, 04 Prediction & Career, 05 Annotation, 06 Review. Stable route slugs, database tables and permissions unchanged.

**Changes:** `index.html` b11437ff68120f4beffd42dda32f0b6628e981a4; `assets/owner-auth.js` 9c401c1323e89cb88e3ba3249db8e10d563eef27; `docs/SI6_DATA_CONTRACT.md` 70502d6ad92a703e39647155b24b42bc77afb5e4.

**Tests:** static verification passed for sequential numbers, row access classification, prediction workspace title and updated contract mapping; JS syntax passed. Updated browser rendering and real login still pending. Main and scheduled production task unchanged.

## 2026-12-07 — DEV-011: Portal and public department separation

**Decision:** owner requested a concise portal with six entrances and latest edition only; historical archive belongs to Intelligence, Radar and Graph each have a separate public page. Report methodology moved to Intelligence; redundant generic owner block removed. Existing report/manifest paths and restricted route slugs retained. Root-level HTML pages chosen to simplify relative report links on GitHub Pages.

**Changes:** `assets/public-reports.js` 1d0490c1373da8e569b6fca57e5a5b1e6856b9a7; `intelligence.html` c2beb17e27c1280ff265789649a40c8494f4717d; `radar.html` e0f40199ba122b2bb3884c9e34890100da6e8ebf; `graph.html` 73c42e80d2774999b7786e51445179666fbe3f65; `index.html` e7bf0adcc08933d0723d5ac02410a26a0d898c1d; `docs/SI6_DATA_CONTRACT.md` f64d6b9b391d1088ef7dd00488be55c96b724a60.

**Tests:** static page section and navigation checks passed; shared report JavaScript syntax passed; simulated DOM with the actual two-record development manifest showed latest report correctly on both portal and Intelligence, both archive entries and empty-search state on Intelligence. No real browser render of this revision yet. Radar and Graph are honest empty-state scaffolds, not implemented data views. No report files, manifest, authentication, main or production automation modified.

**Next:** refresh local preview files, verify navigation and private login, then build functional department content.

## 2026-12-07 — DEV-012: Intelligence page section order

**Decision:** owner requested report methodology above the latest edition. Order: methodology, latest edition, historical archive. Homepage and other departments unchanged.

**Changes:** `intelligence.html` 140cd64056abafcc1f5c316779a103567aa5f472.

**Tests:** static section order verified; all other page content unchanged. Browser refresh verification pending. Main, authentication and scheduled task unchanged.

## 2026-12-07 — DEV-013: Local preview acceptance checkpoint

**Evidence:** after the request to test all three restricted department entrances and relocking on logout, owner reported that the local preview works. Record as user-reported browser smoke-test success; individual outcomes and network traces were not independently inspected. Earlier hosted positive authentication and SQL role tests remain recorded in DEV-004 and DEV-007.

**Changes:** log only. Portal and department layout remain as in DEV-011/012; committed login configuration stays disabled. No main merge or scheduled task change.

**Remaining:** explicit negative HTTP tests, session-expiry/rate-limit verification and credential hygiene before sensitive private data or production release. Verify the scheduled V3 end-to-end delivery before production pipeline changes. Next business development priority: Annotation (optional independent ratings, notes and bookmarks).

## 2026-12-07 — DEV-014: V3 partial acceptance and safe publication recovery

**Evidence:** owner supplied the scheduled V3 run summary reporting four verified articles, 11,774-byte HTML, successful Gmail body and attachment delivery, and halted GitHub publication due to commit identity. Gmail delivery and source research were not independently replayed in this session. Repository reads independently confirmed main still at 241fad1bdae258be4f1f9dc6497d79f510ae614a and the unpublished report contains 11,774 UTF-8 bytes, valid date/count, and preserves both previous manifest entries. No script or email-like strings found in the recovered report; these are limited static checks, not a complete content audit.

**Decision:** use existing GitHub connector after the owner enabled email privacy and removed public personal name. In a separate private test repository, actual file and Git-object commits passed author/committer identity checks (4/4) in Actions run 47976913090. A separate Actions run 47977182015 confirmed the original unpublished candidate failed both identity checks; do not attach it to any branch. Created a fresh commit with the exact recovered tree and current main parent: cfef4d0095058de091302e1291a7b761622dd071. Actual Actions run 47977274881 passed tree/parent equality and both identity checks (3/3). Compared candidate to main: only manifest.json and reports/2026-12-07.html differ. No private identities or credentials logged.

**Changes:** unpublished release candidate only, plus this log entry. Private identity-check workflow revisions: 1b70c2b72230e6b3b25015fa49c1218a9f2b2dcb, 0560979f0a08dcc693106d8800feb65a5e648ca5, ba5e9c69fb75ba7308da52303729aa5f1e2c8208. No production ref updated, no SI6 merge, no new email or scheduled task change.

**Remaining:** obtain explicit approval for report-only fast-forward of main with expected parent verification, then check actual Pages delivery and synchronize the dev archive. Future scheduled runs still require reliable identity checks and explicit authorization before changes to their instructions. Historical development commit metadata not audited. V3 full end-to-end acceptance remains pending.

## 2026-12-07 — DEV-015: Authorized report-only production publication

**Authorization:** owner explicitly approved publishing the verified December 7 report and manifest to main, without merging si6-dev or changing scheduled tasks.

**Execution:** preflight confirmed candidate cfef4d0095058de091302e1291a7b761622dd071 is exactly one commit ahead of main at 241fad1bdae258be4f1f9dc6497d79f510ae614a and differs only in manifest.json and reports/2026-12-07.html. Non-forced ref update with expected parent returned success. Readback of main confirmed the exact expected blob SHAs, 11,774-byte report, and archive dates December 7, 2, and 1. No other production files changed.

**Limitations:** direct web checks of Pages HTML and manifest returned tool accessibility errors, not confirmed HTTP failures or success. No Pages workflow run was visible in the initial push query. Online delivery and future unattended publication remain unverified. No scheduled task change or SI6 merge. Historical commit metadata audit remains outstanding.

**Next:** verify public Pages delivery, synchronize dev archive, and obtain separate authorization for any scheduled instruction changes.

### DEV-015 follow-up — independent online delivery acceptance

A private test-repository workflow, commit f2c35198fcc888e6902be6cc6068cdc62c4e168b, independently retrieved both public GitHub Pages URLs. Actual Actions run 47977838711 completed successfully: manifest.json HTTP 200, 1,268 bytes, exact Git blob hash match; reports/2026-12-07.html HTTP 200, 11,774 bytes, exact Git blob hash match. Both checks passed. This closes the report-only online publication recovery gate, but is not proof of an unattended V3 full run because production publication was manually authorized and repaired after the scheduled run. No production task changes. Next: separately authorize any automation changes; reconcile the development archive without overwriting reports.

## 2026-12-07 — DEV-016: Reverse synchronization from production to development

**Authorization and objective:** owner explicitly authorized merging main into si6-dev while preserving all development work and historical reports, with no changes to main or the production scheduled task.

**Preflight:** main at cfef4d0095058de091302e1291a7b761622dd071; development at c1a35aad000705889571434a43582c1596a5764e; one production commit not yet in development, 57 development commits not in production. Confirmed only manifest.json and reports/2026-12-07.html differ on production since the common ancestor, development had no changes to either path, prior manifest entries preserved, and both earlier report blobs matched.

**Execution:** PR #1 (head main, base si6-dev), verified exactly two changed files, merged using GitHub merge method with expected main head. Merge commit d5df0704048cb92dfbace3bff35dc90979ade089. No squash or rebase, retaining both histories.

**Actual verification:** old-development to merged-development comparison shows only the two intended report files changed. Main head unchanged at cfef4d0095058de091302e1291a7b761622dd071; development is zero commits behind main. All three report blobs (December 1, 2, 7) and the manifest are identical between branches. All prior development files preserved by the verified diff. No production scheduled task operations performed.

**Limitations / next:** no browser regression run in this step; V3 unattended end-to-end acceptance and full private-data security gates still pending. Next development priority: define Annotation feedback contract and implement optional daily ratings, notes, cross-department feedback and safe quality improvement workflow. Do not merge si6-dev into main without separate approval.

## 2026-12-07 — DEV-017: Annotation and six-department update contract

**Goal and decisions:** owner agreed to staged V4.0 rollout and continued development. Defined 05 as a private reading/assessment workspace plus explicit optional quality feedback to 01–03. Keep three independent nullable 1–5 ratings, private notes and bookmarks separate from feedback. Separate report-level assessment keyed by date from article-level assessment keyed by stable public ID. All three current report bundle paths returned 404; preserve existing HTML and support issue-level assessment without inventing historical article IDs. Plan additive migration 002 and feedback lifecycle; owner-managed current status initially, not an immutable event history. Public editorial thresholds and evidence rules remain unchanged; no automatic score changes or private data transfer. Six department cadence specified, with review execution time and automation deferred for approval.

**Changes:** docs/SI6_UPDATE_POLICY.md (5e912421d434cc50879baaacc4c15400fb8ed82f); docs/SI6_DATA_CONTRACT.md (8a52d67c53491f6ed830ab35d6bd2570b5fbfc46); docs/SI6_EDITORIAL_POLICY.md (c393955f0410d1da6eb905c0bd3dc7add6545266). Existing documentation retained; cross-references appended. No implementation code, migration, authentication config, main or scheduled task changes.

**Actual verification:** reread policy and both linked documents from GitHub; six policy sections present; both links present; original contract/editorial text preserved; diff contains exactly the three expected documentation files before this log; applied migration 001 blob unchanged; main still at cfef4d0095058de091302e1291a7b761622dd071. Seven static checks passed. Existing report bundle lookups returned 404 for December 1, 2, 7. No runtime/SQL/browser tests conducted in this design-only milestone.

**Limitations and next:** issue and feedback tables, app UI, target validation, hosted persistence/RLS tests, session and credential security gates remain pending. Existing Work task cannot consume private feedback; no new integration or schedule authorized. Next DEV-018: implement additive issue assessments and private annotation UI for HTML-only and validated bundle modes; test with synthetic records before live hosted acceptance. DEV-019 follows for feedback. Main remains untouched.

### DEV-017 addendum — approved relationship explorer product direction

**Decision:** owner accepted dual Technology/Industry network views, graph above searchable term index, synchronized highlight and local views, with technical products and engineering constraints distinguished by color. Industry view retains circular node-link network; a company has one canonical ID and separate evidenced edges to multiple industrial roles. Cross-view navigation uses shared canonical data. Optional layers, topic grouping, path search and historical replay are staged later; no per-term model-generated graph. Exact visual palette and versioned schema extension semantics are deferred to implementation.

**Changes:** docs/SI6_GRAPH_DESIGN.md (f1075767b0db159c1fcc47bc8da4c1a4c6c8809a); docs/SI6_DATA_CONTRACT.md (85646422c76bdd69ffc591a17dc78780b962ee2b). Seven static checks passed: exact docs-only diff, link, original contract retention, unchanged v1 schema, unchanged graph page, unchanged main, six design sections. No runtime tests. Existing schema lacks role nodes/has_role and planned specialized relation types; no such records are authorized in v1 bundles. No private information, migration or scheduled task changes. Graph implementation remains planned for V4.1; DEV-018 annotation remains next.

### DEV-017 addendum — weekly adaptive feedback cycle

**Decision:** owner requested daily optional ratings/evaluations, automatic weekly analysis and next-week preference adjustments without routine manual triage. Replaces on-demand-only review design; retain private-only notes unless explicitly eligible. Propose Monday 09:00 Toronto analysis of prior calendar week; exact schedule not activated. Weekly private strategy consumed by daily engine; bounded research/presentation preferences only, immutable editorial eligibility/evidence rules; no-feedback and failure fallback, no raw private data in public artifacts. Automatic triage requires verified action before resolution. Add scoped integration and end-to-end weekly cycle to proposed V4.0 release gate. No routine owner approval for bounded adjustments after activation; production activation still requires explicit authorization.

**Changes:** docs/SI6_WEEKLY_FEEDBACK.md (71151ca29db1457fdd4f83f1b75c278930e0a5ec); docs/SI6_UPDATE_POLICY.md (d799ea877d9c54fc4617df8d80a23b6ff819cc9a); docs/SI6_EDITORIAL_POLICY.md (f0dd650407f8127e3351953db7ae55495f8a97d4). Seven static checks passed: exact docs-only diff, cross-references, two prior documents preserved, six sections, migration 001 unchanged, main unchanged. Plugin directory lists a Supabase connector, but no scoped-access or scheduled-runtime test has been performed; broad administrative access is not accepted for routine feedback processing. No runtime tests, schedule operations, credential or database changes. Next DEV-018 implementation; prove least-privilege machine integration and weekly strategy consumption before production.

### DEV-017 addendum — optional evaluation of weekly analysis and strategy

**Decision:** owner requested optional feedback on weekly analysis and adjustments themselves. Add independent optional analysis/strategy rating and evaluation, with proposed per-adjustment support/revise/oppose control. Version-link targets, process new/edited feedback at next weekly cycle even when no daily ratings exist, prioritize explicit owner corrections over weak inferred preferences within existing hard rules, report action outcomes; no mandatory approvals or per-comment AI reruns. Existing explicit pause remains separate. No private data enters public output.

**Changes:** docs/SI6_WEEKLY_FEEDBACK.md section 7 (7b8cbf034a61d56092305dc1ec95c861f9799027). Six static checks passed: single-document diff, prior policy preserved, new section, unchanged main, version-targeting rule, no extra model call rule. Design only; no implementation, database, runtime, scheduled task or production changes. Exact UI and private schema remain to implement and test; next DEV-018 as planned.

## 2026-12-07 — DEV-018: Owner annotation UI and additive assessment persistence

**Goal and decisions:** implement daily optional issue/article assessments, separate personal-only note from explicitly weekly-eligible evaluation, independent article bookmark, explicit current-record export, and verified save/readback. Legacy HTML issues use date-keyed assessment; article controls only for compatible v1 bundle with schema/target integrity checks. One target editor at a time, native labeled selects for three nullable scores, no defaults. Existing private data untouched. Add migration 002, never rerun/edit 001. Same authenticated owner gate; scoped REST calls with memory-only session, abort/discard stale responses, clear private DOM on lock. No automated weekly processing yet. Global bookmark/history dashboard is not part of this first editor; historical issues can be selected and read individually.

**Changes (commits):**
- supabase/migrations/002_si6_issue_assessments.sql — 81c59daabc3f486bacc6e9bfb0407164d6733b4d.
- assets/annotation-core.mjs — 7bff373e918be067a694a568fe528ec454539545; score validation 0731887aea74b26fbbfcde3c5a6a8fc0e90928cc.
- assets/owner-annotation.mjs — 401c32f6eb2cfc42227c3f0892aaa831d956f244.
- assets/owner-auth.js — ce51a5f699c10d55c56b817aad486a0e46d2d610.
- owner/index.html — e572cf73110412af13aa618a426dea5a8227de7e.
- tests/annotation-core.test.mjs — b35d3fb744db0a6d08b66c0c4c93b35cff88c1cf; future archive resilience 52dce024ef268d0e68f9ddc954594eacd1ce734f.
- supabase/tests/002_issue_assessment_access.sql — 36f8a8cca42d4dfd6ba70657a559e402abe65db5.
- tests/annotation-browser.test.mjs — 67f928818f05e3b1a4ad6e7f529f5357faa859d5.
- docs/SI6_AUTH_SETUP.md — a480ea6c2cf3a8092b66b653b365f6b0f96e90fd.

**Actual tests:** private test-repository workflow revision eb1ecc2e0e55e22a71e2d00c7f79c794be7e182d, Actions run 47985868272, job 147206049539, completed success. Pinned public development revision 67f928818f05e3b1a4ad6e7f529f5357faa859d5. JS syntax checks passed; seven annotation core tests and ten existing editorial-selection tests passed. Actual isolated PostgreSQL instance with synthetic auth.uid/roles executed migrations 001/002 and SQL tests 001/002 successfully; owner roundtrip, nullable scores, rejection of invalid values, anon/nonowner denial, bookmark independence and rollback verified. Actual headless browser against synthetic HTTP responses passed department isolation, legacy/structured target selection, save/readback/clear/delete, independent bookmarks, logout/stale response discard and simulated auth rejection. Earlier run 47985640215 also passed JS/SQL at prior revision. These are isolated/synthetic tests, not live hosted Supabase or production acceptance. Five post-change repository checks passed: exact nine-file diff, unchanged main, unchanged migration 001, disabled committed auth config, all three historical report blobs and manifest unchanged.

**Limitations / next:** migration 002 not applied to hosted project; live PostgREST default/upsert/readback, real HTTPS auth/expiry/rate-limits, credential rotation/hygiene and actual hosted browser test remain pending. Browser validator implements the known v1 JSON Schema keyword subset and local article-target checks, not complete source verification or graph replay. Current three reports lack structured bundles, so article mode/bookmarks exercised with synthetic fixture only. Global history/collection view, feedback queue, weekly output feedback and least-privilege scheduled analysis/strategy integration not implemented. Next DEV-019 explicit feedback and weekly data/interface groundwork, then hosted migration and acceptance per DEV-020; do not enable main or change scheduled task without approval.

### DEV-018 correction — unified daily feedback input

**Owner clarification:** no separate personal-note feature; one optional daily feedback field plus independent ratings, all new daily feedback eligible for weekly analysis. Weekly analysis/strategy evaluations remain optional. Preserve non-public access controls, not an additional user workflow. Remove separate note editor and avoid separate routine feedback forms. Legacy note column/data retained for compatibility; UI save/delete preserves loaded legacy notes, export excludes them, no automatic ingestion. No destructive migration.

**Changes:** assets/owner-annotation.mjs (d5cdacb101606157348c8a8d02daca9c1d15574d); tests/annotation-browser.test.mjs (bdbb38014054829dd67cb69730b24305292bf3e3); docs/SI6_WEEKLY_FEEDBACK.md section 8 (5037ad586b5e4a4d34edcea8a4f037d4faf176e0). Private Actions run 47986573612 / job 147208369137, success, pinned bdbb38014054829dd67cb69730b24305292bf3e3: seven core tests, ten editorial regressions, isolated PostgreSQL tests and synthetic-API browser tests passed, including single textarea and weekly feedback roundtrip. Four post-change static checks passed (exact diff, main unchanged, single field, migration 002 unchanged). Legacy note preservation logic not separately exercised with pre-existing note fixture. Local standalone UI preview supplied outside repository using public manifest and in-memory demo adapter; Chromium set-content tests confirmed single input, demo save, switching issues and empty fresh session. Container file:// navigation blocked by administrator; no hosted preview deployed. No real database or production schedule changes. Next: implement weekly analysis/strategy review interface and unified automatic feedback workflow, then live integration and acceptance.

### DEV-018 hosted development smoke test (owner-assisted, 2026-12-07 Toronto)

Owner supplied a screenshot showing successful execution of migration 002 in the dedicated Supabase project, then reported the repository SQL test 002 passed. Owner confirmed local website save, logout/relogin persistence and deletion/reload smoke test without problems. Evidence is user-assisted, not independently executed by the assistant against hosted HTTPS. Existing credential hygiene, expiry/rate limits, negative direct HTTPS access and weekly machine integration remain outstanding. No production acceptance or schedule change. Proceed to DEV-019 weekly analysis/strategy UI and version-linked optional feedback. The unified daily editor remains the only routine daily feedback entry point.

## 2026-12-08 — DEV-019: Weekly analysis and strategy feedback interface

**Goal / design:** maintain a single daily optional feedback editor; add three tabs in 05 for daily feedback, weekly analysis and strategy. Weekly output is read-only to the browser owner; feedback is independently optional and bound to a real immutable target identity (output version + overall or adjustment key), with per-adjustment support/revise/oppose, nullable overall rating and text. No fake outputs, approval gate or automatic model invocation from UI. Separate version rows for analysis and strategy; explicit status and week start; unique active strategy per week. Bounded queries (latest 50 versions per kind, max 101 targets per version) and single feedback-list request per version. New database tables 003 are additive; no automated writer, activation lifecycle or machine credentials yet. Existing daily input remains available.

**Changes (commits):**
- supabase/migrations/003_si6_weekly_feedback.sql — 779d9f0bf9f9cef9c3ea9cebb1c714a8508cd42c.
- assets/weekly-core.mjs — 8db1e3703cf7feb81eccff3976de194e30d28836; bounded query  d9df810eae9f84e54f6c2a0587a070f92ad2df62.
- assets/owner-weekly.mjs — 455ed406c59e727ca63f900941c04ed717be4b6a; save guard/query 2061f6905098d4bc7446c7539807075eaf53bad8; style reuse 6c63bb85bc81c78547872825fdb3b47abc966425.
- assets/owner-auth.js — a08960cb3dfffa1208592658aa7ce6c25c3e8331.
- owner/index.html — e4f56698f288994f568c03b83c33ec066763fc8d.
- supabase/tests/003_weekly_feedback_access.sql — 34250e63f2585821e6ff0aa89be2ed070c3c3a69.
- tests/weekly-core.test.mjs — aa34fff64d546ef0e2b882b24f78db32ed0ba56c.
- tests/annotation-browser.test.mjs — 4f8d927b5208f21a691aa58d2578b17c6d9fbd77; auth-denial wait fix 996532a96be2c17577d0e1f310d26dcb7021baba.

**Actual tests:** private Actions run 47990908390 passed 12 core tests, 10 editorial tests, isolated PostgreSQL and weekly browser assertions, but failed the final simulated auth-denial wait (transient workspace hidden immediately). Corrected test to wait for locked state rather than transient visibility. Rerun 47991082568/job 147223213197, private workflow revision 2f6d3b598f4533222c07c16d634fc0255485544e, pinned public revision 996532a96be2c17577d0e1f310d26dcb7021baba, completed success. All 12 core (7 daily + 5 weekly) and 10 editorial tests passed; migrations 001/002/003 and database-role tests executed on isolated PostgreSQL with synthetic auth roles; version constraints, revision changes, read-only output, guest/nonowner denial, rollback verified. Headless Chromium with synthetic HTTP API passed empty-output state, optional analysis text, adjustment disposition, history isolation, clearing, logout, previous daily workflows and auth denial. Five repository checks passed (exact eight-file diff, main unchanged, 002 unchanged, config disabled, manifest unchanged). These are not hosted weekly-feature acceptance.

**Limitations / next:** 003 not yet applied to hosted Supabase. No actual weekly output, aggregation, scheduled model analysis, scoped machine interface, policy activation/consumption, pause switch, durable processing ledger or correction triage implemented. Feedback row revisions are tracked; deletion/late-edit processing and generated-output version immutability for future machine writer need explicit integration rules and tests. History currently capped at 50 versions per kind. No new routine feedback forms. Next apply 003 and test real hosted database and frontend empty states, then design and test least-privilege weekly runner and daily read-only strategy route before any schedule activation. Preserve prior daily feedback and historical reports. No production merge or scheduled-task changes.

### DEV-019 hosted migration and access checks (owner-assisted, 2026-12-08)

Owner reported migration 003 and repository SQL test 003 successful in the dedicated hosted Supabase project. Local update/empty-state check was requested; owner asked to proceed without separately describing the screen results. Do not count real browser weekly feedback roundtrip or actual generated-output acceptance as verified. Next DEV-020A builds and tests deterministic weekly input and constrained strategy contract; separately verify machine transport before integration. No production changes.

## 2026-12-08 — DEV-020A: Deterministic weekly analysis input and bounded strategy

**Goal / decisions:** implement the pure computation contract before provisioning machine access. Fixed preceding Monday–Sunday review, Monday 09:00 Toronto cutoff with DST; verified issue/article registry; separate score distributions and counts (null excluded); topic association only for verified article targets; explicit weekly feedback may trigger review; no new revision/outstanding work means retain strategy. Collapse superseded pending revisions to latest per target and consume eligible revision IDs only after a future transactional successful commit. Deletions are tombstones, not negative ratings. Strict six-field policy, initially fixed taxonomy (11 topics, at most four priorities) and standard/more levels; separate discovery/presentation hints, no arbitrary free-text preferences or hard-rule overrides. No direct model call or storage. Bounds require recoverable overflow handling in future adapter.

**Changes:** scripts/weekly-feedback.mjs 936f155cc12178f98a5f68faf5ae697e06e8d4cb and 7c01e2824fb7ae8da227ab0a371e219890e95e4b; tests/weekly-feedback.test.mjs d08464358fa2376d186ccaae3104633b0e8d7dd4; docs/SI6_WEEKLY_RUNNER.md 264b1889fc10aea49c3de03a073d14515abf22fc.

**Actual tests:** private workflow d97620098937b6895011d675687653cfeaedd3d7, run 47994654252 / job 147234987871 success, public revision d08464358fa2376d186ccaae3104633b0e8d7dd4. 21/21 core tests (9 new weekly computation, 12 prior UI core), 10/10 editorial regression, isolated PostgreSQL migrations 001–003/role tests, synthetic API browser regression all passed. Checked exact three-file development diff and unchanged main. No hosted AI execution tested.

**Blockers / next:** no connected restricted machine path to hosted Supabase confirmed. Available Supabase plugin advertises broad administration and is not installed; do not treat it as scoped scheduled access. Implement durable transactional revision journal/snapshot reconstruction, trusted archive mapping and bounded input adapter; secure distinct weekly writer/daily reader routes, server-side output validation, publication/consumption transaction, immutable versioning, fallback/pause, correction evidence and idempotent real scheduling test. Module currently relies on trusted adapter for target identity, cutoff snapshot, journal completeness and pending revision set. No actual daily strategy enforcement or weekly model output has been generated. No new migration to run or frontend update needed for this pure module. No changes to production or schedule.

## 2026-12-08 — DEV-020B: Transactional feedback journal and cutoff snapshot

**Goal / decisions:** record eligible daily issue/article and weekly output feedback mutations atomically with their source writes. Add unexposed private journal, installation origin, statement-level advisory transaction lock and row capture. Stable server sequence/UUID/event time, normalized allowed fields only; no-op and legacy-note-only edits ignored, clearing eligible fields emits tombstone, in-place retarget denied. Backfill existing eligible feedback at installation time without inventing older history. Admin-only snapshot returns latest nondeleted revision at cutoff. No browser or machine access grants; previous migrations/frontend unchanged.

**Changes:** supabase/migrations/004_si6_feedback_journal.sql 5f8ed49ca19148ee7186800198fe1ceff65dc2cf; supabase/tests/004_feedback_journal.sql 27f3f11cbe67506ad0fca5b76cc5cdae08b00549; docs/SI6_WEEKLY_RUNNER.md 51bfbfa9a732d02c0e4e12e7e96d2aba1862d1d2.

**Actual tests:** private workflow b3c173acf24812fec81143564b9ee29f715a1354, run 47995660031 / job 147238254200 completed success, pinned source 27f3f11cbe67506ad0fca5b76cc5cdae08b00549. 21/21 core and 10/10 editorial tests, isolated PostgreSQL 001–004 migrations/tests, seeded pre-installation backfill with excluded legacy note, journal role denial, no-op/edit/delete/rollback and cutoff snapshots, baseline count after rollback, synthetic API browser regressions all passed. Exact three-file diff and main unchanged verified. No hosted migration 004 or independent real scheduled acceptance.

**Limitations / next:** install 004 with application quiescent and run rollback SQL test if proceeding. Preinstallation history unavailable. Recorded mutation time is not commit time; concurrent/long-running transaction cutoff protocol requires dedicated validation. Protected journal stores superseded eligible text for snapshot reconstruction; production retention and withdrawal/purge policy must be resolved before real AI use. No consumption ledger, verified archive loader, scoped machine transport or atomic publication yet. Next DEV-020C: durable run/snapshot identity, revision consumption, strategy validation and atomic publication/read fallback, then verify distinct machine scopes and actual Work transport. No production merge or scheduled-task changes.

## 2026-12-08 — DEV-020C: Pinned weekly runs and atomic strategy publication

**Goal / decisions:** add admin-only durable run identities (one per effective Monday, one open run), server cutoff/watermark and exact pinned revision manifest; reconstruct snapshot and latest pending changes without changing inputs during analysis. Validate exact model output and six-field policy in PostgreSQL, publish analysis/strategy/targets/structured policy/verification tasks/consumption/completion in one transaction. Successful retry returns original strategy; abandonment leaves revisions unconsumed. Empty weeks skip only without pending revisions, unapplied proposals or recorded verification tasks. Late results remain proposed and are available for subsequent review; only timely active versions may supply daily structured policy, otherwise last valid active policy or baseline. Separate free-text analysis from daily policy; no new browser/machine access.

**Changes:** supabase/migrations/005_si6_weekly_lifecycle.sql 87fcc72bfe0a4f3142abc5afc6b4c83cd87594cf, 82e1c9729443866797fecb50ca6c0a1f96a7dcb6, 64f1127408a4995dd489fd54f2bc1ffd3106d615, 6653e62b48f3bbdb630debb6667bf389d743ce0a; supabase/tests/005_weekly_lifecycle.sql 3da57e577bcdbfe39ff068cb81fbf13824141bce, 63fcd3a3d57de1e328afa51e26889bfd545d51ae; docs/SI6_WEEKLY_RUNNER.md 684915d1c95c824fb96e411c528eb99ba876d917.

**Actual tests:** initial private Actions run 47996197968 succeeded against initial lifecycle. Subsequent manifest/late-proposal changes exposed SQL dollar-delimiter errors in runs 47996360611 and 47996483208; fixed both. Final private workflow revision 41bcbe212826c333c87221768ea33858a4d8ce5e, run 47996571224 / job 147241253701 completed success, source pinned 6653e62b48f3bbdb630debb6667bf389d743ce0a. 21/21 core and 10/10 editorial tests, isolated PostgreSQL migrations/tests 001–005, pinned revisions, manifest, validation, ack mismatch/rollback, publication retry, abandoned revision recovery, late proposal retention, seeded active-policy fallback, empty skip, role denial and synthetic API browser regression passed. Exact three-file diff and unchanged main checked. Timely activation is not independently tested at real Monday deadline; synthetic active fixture is read-path test only.

**Limitations / next:** migrations 004/005 not hosted. SQL test 005 is isolated-only and deliberately constructs historical fixtures; do not run on real feedback. No real scheduled/model run, verified archive mapping, bounded machine transport, authorization credentials, integrated adapter, verification-task resolution, pause switch, retention/purge or concurrent deadline/commit validation yet. Next DEV-020D: implement trusted input/output adapter with verified public archive registry, version context and explicit acknowledgement, then test separate machine scopes and actual scheduled runtime; retain protected editorial rules and no production activation until explicit approval.

## 2026-12-08 — DEV-020D: Trusted weekly adapter, scoped machine transport and hosted upgrade

**Goal / decisions:** implement the remaining weekly runner data path and distinct weekly/daily machine permissions before live provisioning. Verify a pinned public archive with existing manifest/bundle validation; map only exact canonical technology IDs, reject unknown targets and excessive input, preserve pending revisions on failure. Include verified report context and version-bound weekly context; expose only structured policy to daily machine. Weekly and daily use separately bound non-owner Auth identities. Default deny, no machine identities bound, adaptation paused. Add owner-only pause/resume and actual structured strategy display. Provider-neutral HTTPS transport accepts only publishable key and credentials injected from trusted secret storage; no real model API call. Recover previous unfinished runs without consuming their revisions. Consolidate migrations 004–006 with installation assertions in a single atomic upgrade bundle for current hosted 003 installation.

**Changes (commits):**
- scripts/weekly-runner.mjs — 1bd0301c31213b04471ae83279742705a4c91a74, 59fbd804d1d3c06f2f37c91caae91a26b32bfb94.
- scripts/si6-machine-client.mjs — e75d8bf58564b7e48925264627cc8517ad883880.
- supabase/migrations/006_si6_machine_scopes.sql — fac5ba87c36370bac0d0508c8bcb51ad45763a3c, e18c03574efa072c126be662a61cd788ee1261a5, 184461c98408d903028ceccc5936ec5da5153ba8.
- supabase/tests/006_machine_scopes.sql — 70e6ba745381ddb7227a848732f06886c11b9fc4, 01735965202d8b5fe8d14e3b941414289f23f3ea.
- supabase/tests/006_hosted_preflight.sql — febaad098bf3f74aa5248b8c59efae79e289ee68.
- supabase/setup/upgrade_003_to_006.sql — 1d2e683741f3d8dcde3b7db21ed2db87fe78efad.
- assets/owner-auth.js — 943f5b65734df591d44b8aa1bcd149b4e0a6499c; assets/owner-weekly.mjs — 24061689fa43b451942f4cd8771446321f2bca5e.
- tests/annotation-browser.test.mjs — 084802d0b7126b828315c62ef7943f9b8c2f8c33.
- tests/weekly-runner.test.mjs — 16fa01bc93a02c31d58f822811e82cc8792e001b, b9768adda73609b309da5cb75266721c254adb64.
- tests/si6-machine-client.test.mjs — 4268cf3a160de32236ad8d6ef6835a251b9e5864.
- tests/weekly-postgres-e2e.mjs — f4cf57c7def4be2a3cf602e660d7b0c0f3eb7219.
- docs/SI6_WEEKLY_RUNNER.md — f86b90b02b371ce3be8b8cfe559fe49e5289999d.

**Actual tests:** isolated private workflow runs 47997509043, 47997804783 and 47998079747 succeeded for successive revisions, including actual scoped PostgreSQL publish and JavaScript orchestration with synthetic model. Final workflow revision 7287eff3b3be5f2320117ae58d3b6f22d75910af, run 47998327955/job 147247061545 completed success, pinned public source 1d2e683741f3d8dcde3b7db21ed2db87fe78efad. 30/30 core tests (9 new), 10/10 editorial regression, isolated PostgreSQL installation of 001–003 plus exact atomic 004–006 upgrade and preflight, all role/rollback/lifecycle tests, JavaScript end-to-end against actual PostgreSQL RPC functions using synthetic auth roles and synthetic model result, completed-run retry, owner feedback journal, seeded active-policy daily read and pause, synthetic HTTP browser regression passed. Five static checks: exact thirteen-file diff, unchanged main, disabled config, unchanged manifest and unchanged migrations 001–005. No real hosted machine HTTPS or model/schedule execution tested.

**Blockers / next:** owner action required: close local website and run upgrade_003_to_006.sql once in existing hosted project at 003, then report successful output; leave adaptation paused. Do not run separate 004–006 or isolated fixture tests after bundled upgrade. Need two scoped machine Auth identities, verified secret injection and real runtime selection; available broad Supabase management plugin is not a scoped scheduled route. No unauthorized model API expenditure, credentials in prompts, or public feedback transport. Concurrent open invocations may duplicate model calls (publication remains idempotent); actual deadline/commit timing, archive mapping/source coverage, retention/purge, verification-task resolution, overflow recovery, HTTPS authorization, actual daily strategy application and scheduled loop require further work/acceptance. Current archive loader uses local structural validation and exact topic mapping, not independent source verification. Transport failure uses neutral hints; DB retains last valid active policy. No main merge or production task change.

### DEV-020D hosted installation checkpoint (owner-assisted, 2026-12-08)

Owner screenshot showed duplicate relation feedback_journal on a repeated combined-upgrade attempt. Do not infer the first execution path from that error alone. Owner subsequently reported success of the repository read-only 006_hosted_preflight.sql. This supports installed objects, expected role grants, triggers, bound owner and paused/unbound initial machine state as checked by that script; no independent live HTTPS verification. Do not rerun migrations 004–006. Actual machine identities remain unprovisioned, no model execution or schedule changes.

Runtime investigation: official ChatGPT Work cloud browser documentation (https://help.openai.com/en/articles/20001280-using-cloud-browser-in-chatgpt) documents secure sign-in and sessions lasting until expiry; actual availability, scheduled session reuse and scoped SI6 gateway compatibility must be tested on the owner's account. Official custom MCP documentation (https://help.openai.com/en/articles/12584461-connecting-custom-mcp-servers-in-chatgpt) identifies full custom MCP support for Business/Enterprise/Edu; do not assume available on the owner's account. Prefer evaluating Work-compatible restricted access before requiring paid API infrastructure. No Supabase admin connector, owner credentials or service role for unattended jobs. Two distinct dedicated non-owner Auth identities are required irrespective of runtime; owner must create them securely before binding and real HTTPS scope tests. Leave adaptation paused. No secrets or identities recorded in this log.

## 2026-12-08 — DEV-020E: Runtime capability verification gate

**Goal / decisions:** avoid premature machine-account creation. Mandatory requirements are scoped weekly vs daily authorization, unattended secret handling and no owner/admin credential sharing; two Auth users are an implementation choice. Reviewed official Cloud environments, legacy Cloud and Work browser documentation. Modern Codex Cloud HTTP/network secrets support proxy substitution by allowed HTTPS domain; this is a candidate, not yet verified for this account or its scheduled jobs. Legacy setup secrets and persistent browser sessions are not equivalent. Prefer non-sensitive publishable-key header probe and a separate one-time scheduled execution with approved environment before credential provisioning. No actual provider or plan upgrade chosen.

**Changes:** docs/SI6_WEEKLY_RUNNER.md 6f090e322b4f988d40a9a1483a75f38d554b60cd. Documentation only; no migration, runtime code, UI, schedule or production deployment changes.

**Actual checks:** Automations list returned four ECE-related records, all disabled; inherited environment metadata unavailable. No credentials or private data read. Official documentation confirms feature design, not account availability or successful live connection. No new executable test performed; prior DEV-020D regression remains the last code-test evidence.

**Blocker / next:** owner opens Settings > Codex Cloud > Environments (if present) and confirms whether modern HTTP secrets control is available. If absent, evaluate supported runtime alternatives before adding accounts. Test non-sensitive HTTPS access and scheduled environment selection first. No production task modification, machine binding, paid API or adaptation enablement.

### DEV-020E cloud readiness probe (2026-12-08)
Owner confirmed modern Codex Cloud settings/Personal vault visible; environment creation picker only displayed GitLab. No need to connect GitLab for the GitHub repository. Official Cloud environments guide supports default environment without repository and environment-level HTTP secrets. This chat exposes GitHub and automation tools but not cloud environment creation/editing or interactive computer controls. No live cloud setup or secrets can be provisioned here.
**Changes:** scripts/cloud-preflight.mjs 6f732029b63512e3df0d522dde14c5ece16374e4; tests/si6-machine-client.test.mjs e5df1f8ddcb7b411581aa6685e07c7a5d3fb26e3; docs/SI6_WEEKLY_RUNNER.md 6cb58f30c7160500df84a001e276761a5469737f. Private test workflow renamed SI6 Development Regression Tests, commit cca735be535b2c3cdddb7def514c4141323e46b5.
**Actual tests:** private Actions run 48003558540/job 147264220344 success, pinned source e5df1f8ddcb7b411581aa6685e07c7a5d3fb26e3. 32/32 core tests including two new mocked HTTP probe cases, 10/10 editorial regression, isolated PostgreSQL tests and synthetic-model end-to-end, browser regression passed. Exact three-file diff and unchanged production main verified. Probe sends only status codes/boolean in output; no real cloud or hosted HTTPS probe executed. No new migrations, services, accounts, credentials, API charges or schedule changes.
**Next / limitations:** user opens Work in > Cloud > Default environment and initiates one setup task; verify HTTP secret placeholder connectivity with non-sensitive publishable key and anonymous owner-RPC denial, then test scheduled environment reuse separately. Actual runtime/credential delivery and owner authorization remain blockers. Probe is not evidence of machine auth or production stability. Keep adaptation paused; do not add infrastructure merely to compensate for unverified platform capabilities.

## 2026-12-08 — DEV-020F: Optional minimal runtime without Codex Cloud
**Goal / decisions:** owner explicitly discontinued the Codex Cloud setup route, not development of 05. Reuse existing GitHub Actions/Supabase and prepare an independently configurable direct model adapter. GitHub Models retired; no assumption of free model API. Explicit owner authorization required for separately metered model calls and optional private derived-policy mirror. No new services, repositories or migrations. No raw feedback, ratings, analysis, secrets or IDs in any handoff repository. Private mirror of six structured fields only would require approval and is retained in Git history. Daily snapshot is not a live read; same-day pause/refresh behavior and schedule handoff remain release gates.
**Changes:** scripts/weekly-runtime.mjs 8403860a17f30d960cde322b79912f9e56c31b42 and 409d8e220662a4de4714e52640f83b18f86a77b5; tests/weekly-runtime.test.mjs bc552e0d963ac4a222a67215682ef3b08c102f05 and 1fd65dec0f7589108bcf7d627cfc0cf1a58946e2; docs/SI6_WEEKLY_RUNNER.md 4ab4ceabee1f118efcf7d08b168d48ae8779c742. Private candidate manual-only si6-runtime.yml 3ef36f9f8332e042c042a9892e849d6089af25af; no schedule, authorization gates, no configured secrets or enable flags. Code pinned to 1fd65dec.
**Actual tests:** private regression run 48007296143/job 147276481367 completed success, workflow ded080ef26a4a24934e65cf3e9eea42cea02b821. 38/38 core tests including 6 new runtime cases, 10/10 editorial tests, isolated DB and actual PostgreSQL RPC end-to-end with synthetic model, browser regression passed. Tested mocked Responses API request format, error/refusal/incomplete result rejection, strict policy validation, archive handling, retry and session cleanup, date-bound atomic private export. Exact three-file development diff and unchanged production main confirmed. Private repo visibility verified private before staging. Manual candidate runtime workflow not run; no actual API charges, hosted HTTPS machine authentication or private mirror of real preferences.
**Blockers / next:** owner approval for paid API path and optional private derived-policy handoff, then provision existing two scoped machine identities and trusted runner secrets, rotate exposed development owner credential before production, real model/HTTPS acceptance and actual daily engine consumption. No production merge, adaptation resume or existing task changes. No guarantee of completion today without authorized live runtime.

### DEV-020F correction — Zero additional expenditure (2026-12-08)
Owner explicitly rejects any additional charges. This is a hard requirement, not a preference for a lower-priced model. Discontinue the paid Responses API runtime route and Codex Cloud setup route. Remove the unactivated candidate workflow .github/workflows/si6-runtime.yml from the existing private test repository (commit 18d1c23d168627e2f26a9b812ceb508cfa38a798); the earlier optional runtime code and mocked regression evidence remain for history, not an approved live execution path. No live API call, provider credentials, new schedule or new CI run initiated in this correction. Production main unchanged. Existing private database and owner UI retained.
Next investigate a ChatGPT-subscription-only model path using existing connected GitHub tooling and minimal private temporary transfer, without publishing raw feedback, policy or analysis. GitHub connector advertises workflow artifact download returning a file reference; latest regression has no artifacts, so actual readable artifact handling and return transport from scheduled ChatGPT are not established. Do not transfer real feedback or generated analysis outside Supabase until the user approves the specific private data path and security tests pass. Private GitHub Actions and artifact storage can incur charges beyond included usage; verify zero-overage limits before initiating further private runs (official docs https://docs.github.com/en/billing/concepts/product-billing/github-actions and https://docs.github.com/en/billing/how-tos/set-up-budgets). If free quota is exhausted, stop/defer, never pay. No additional subscription, paid API, plan upgrade or paid compute authorized. No production changes or claim of completed automation.

## 2026-12-08 — DEV-020G: No-extra-cost connector transport proof
**Goal / decisions:** continue 05 under hard zero additional expenditure. Reuse existing GitHub connector and Supabase Free; no new service, paid model API, Codex environment or private Actions execution. Candidate is a fixed private Issue mailbox and server-side bounded transport using included Supabase Cron/Edge Functions. External storage of actual feedback/analysis/derived policy requires explicit owner approval; issue edit history can retain content after clearing. Not approved for real data yet.
**Changes:** docs/SI6_WEEKLY_RUNNER.md 1ebec61fe113c31beb8e9daa0e9abd52eff2ee0c. Private synthetic Issue #1 created, read, updated, read back, current body replaced with non-sensitive completion message, and closed; no repository code or workflow modifications in the test repo.
**Actual test:** private visibility verified; three existing workflow definitions checked, all path-specific pushes/manual dispatch, no issue events. First create succeeded but test harness expected number instead of issue_number; recovered using returned issue URL without duplicate creation. Exact synthetic input and response roundtrips, final closed state and cleared current body confirmed via live GitHub connector. No raw owner feedback, actual preferences, secrets, paid API calls or private CI triggered. This is interactive connector test only, not scheduled/hosted roundtrip or real model analysis. Exact one-file diff and unchanged production main verified.
**Next / blocker:** confirm whether owner permits bounded eligible feedback and result text in the existing private Issue relay, including provider edit-history retention. If approved, implement minimal scoped server bridge and test with synthetic data before real use; verify actual scheduled task connector access and hard cost limits. A single restricted Issues-only token may require owner setup; no owner password, admin credential or public data transport. If declined, seek direct restricted access; cannot claim automatic loop without a verified route. All previous migrations intact; adaptation remains paused, no schedule or production change.

### DEV-020G route decision — Direct Supabase connection (2026-12-08)
Owner rejected GitHub Issue relay risks and requested a Supabase-based route. Discontinue the private Issue relay for real feedback; synthetic Issue #1 remains closed, no real data transferred. Zero additional expenditure remains mandatory. Official Supabase docs confirm OAuth-based MCP connection, optional scoped grants, and Free-plan low-activity pausing after a seven-day period. Routine daily business access may reduce pause risk but does not guarantee uninterrupted Free-plan availability. Do not add artificial keepalive jobs or upgrade plans. Official Supabase MCP developer permissions are not equivalent to existing narrow weekly/daily RPC scopes; project selection, read-only configuration and OAuth token scopes must be verified independently. Official Supabase plugin is available but not installed; suggested for controlled connection review, not unattended administrator access. Custom full MCP write support is documented for Business/Enterprise/Edu and is not an approved paid upgrade path. Next inspect consent and actual available connector tools; do not grant unrestricted unattended database writes, owner/admin credentials or paid operations. No actual Supabase plugin connection, hosted changes, new CI execution, schedule change or production deployment performed.

## 2026-12-08 — DEV-020H: Live Supabase connector acceptance (read-only checks)
**Goal / decisions:** reconnect official Supabase plugin, avoid any additional fees or infrastructure, preserve existing database. Owner completed authorization; connector tools now available. Use only controlled development access until least-privilege unattended route established.
**Actual checks:** list_projects returned one SI6 project ACTIVE_HEALTHY; organization plan free/tier_free. Real SQL SELECT succeeded on PostgreSQL 17.12. Read-only metadata checks returned owner_bound=true, journal_initialized=true, paused=true, machine_count=0, private_table_checks=true, rpc_grants=true, journal_triggers=true (equivalent predicates to repository 006 hosted preflight). No private feedback text, scores, account credentials or keys retrieved. Connector session current_user=postgres, transaction_read_only=off, bypass_rls=true; connection grants include database/project write, secrets read and deployment-related permissions. Thus interactive connectivity is proven but this connector does not enforce existing machine scopes and is unsuitable for unrestricted unattended writes. No attempt to bypass permission controls. No new paid service, project, branch, CI run, model API call, database change or task change initiated. Production main unchanged: true.
**Next / limits:** investigate whether this existing connection can be constrained at the authorization layer to the existing weekly and daily interfaces, and verify scheduled availability independently with non-sensitive read-only test before enabling any write. Do not treat prompt instructions or SET ROLE in arbitrary administrator SQL as a security boundary. If provider cannot enforce least privilege, keep the connected plugin for supervised development only and leave adaptation paused. Do not add new migrations or redundant services without demonstrated need. No claim of production acceptance.

## 2026-12-08 — DEV-020I: Scheduled connector diagnostic
**Goal / decisions:** verify whether the existing ChatGPT subscription can reuse the connected Supabase plugin in a scheduled run without extra fees, infrastructure, credentials or changes to the production task. Official Supabase MCP documentation (https://supabase.com/docs/guides/ai-tools/mcp) documents project_ref, feature groups and read-only options; these do not establish a narrow RPC-only write capability for the installed plugin. OpenAI scheduled-task and app-permission documentation describes connected-account access and possible action approval pauses. The available permission controls are approval modes, not database role restrictions; do not weaken them. Existing administrator-level plugin access remains supervised only for sensitive operations.
**Actual actions:** inspected automation list; previous four tasks remain disabled/finished. Created a separate one-time diagnostic for 2026-12-08 02:42:11 Toronto, with instructions to select only the named SI6 project and run SELECT 1/current transaction read-only status. No business-table reads, keys, mutations, external data transfers, paid services or production changes allowed. Automation creation confirmed by tool; execution result not yet verified. No recurring job enabled. Production main unchanged: true.
**Next / limitations:** inspect actual diagnostic run result; do not treat task creation as successful execution. If scheduled connector works, determine if supported provider-side configuration can enforce only required RPC access. If unavailable, report the remaining least-privilege blocker rather than silently treating administrator access or prompt restrictions as secure unattended authorization. Adaptation remains paused. No schema or runtime code changes, no additional paid operations.

### DEV-020I result and DEV-020J least-privilege decision gate (2026-12-08)
**Actual scheduled result:** one-time diagnostic recorded completed, latest_result run_id matches last_run id 57069bb0-fd08-8333-bfd8-0c221eeeb3dc. Scheduled 07:42:11 UTC; started 07:42:47.620369 UTC; completed 07:43:00.597922 UTC. Run report confirms actual Supabase list_projects and SELECT returned si6_probe=1, read_only=off, requires_user_action=false. No business data or writes requested. This verifies reported scheduled connection reuse, not perpetual token validity or safe write authorization. No additional scheduled task created in this turn.
**Least-privilege review:** Supabase MCP docs (https://supabase.com/docs/guides/ai-tools/mcp, updated Dec 2) recommend project scope, read-only role and restricted features; SQL destructive confirmations are guardrails, not a permission boundary. Current installed plugin grants arbitrary SQL and prior live session was postgres with bypass_rls=true. Available plugin controls are approval settings, not SQL function-level authorization. Do not lower approvals, modify postgres role, bypass RLS, or deploy arbitrary SQL as production automatic access. Direct custom remote MCP write support on personal Plus is not established (https://help.openai.com/en/articles/12584461-connecting-custom-mcp-servers-in-chatgpt).
**Potential supported narrow tool path:** current OpenAI Sites documentation (https://help.openai.com/en/articles/20001339-creating-and-using-chatgpt-sites) states Sites hosting is currently included with Plus subject to usage limits; https://help.openai.com/en/articles/20001547-hosting-a-plugin-with-chatgpt-sites and https://help.openai.com/en/articles/20001256-plugins-in-chatgpt describe personal-account Site-hosted MCP tools with narrow read/write actions. This is distinct from arbitrary custom remote MCP and from Codex Cloud. No Site or plugin creation tool is exposed in the current chat. If owner elects to test, use a private synthetic-only site with just a read probe and bounded write probe, no external database, no credentials, no extra fee or credits; verify actual scheduled tool access and approval behavior before considering a tiny adapter reusing existing weekly/daily Supabase RPC and server-side scoped secrets. No visitor connected-account access presumed to transfer into scheduled jobs. Do not build another website, database or live bridge before this capability gate; avoid persisting real feedback in Sites. Hosting and scheduling are unverified on owner account. If unavailable, maintain supervised writes only or obtain explicit owner decision on remaining functionality; never present privileged access as least privilege.
**Actual changes:** documentation only. No database writes, extra service, paid API, CI run, recurring schedule or production changes. Production main unchanged: true. Adaptation remains paused. Next action is owner-side capability check for private Site-hosted plugin if desired; all existing code remains intact.

## 2026-12-08 — DEV-020K: Private Site-hosted plugin interactive acceptance
**Goal / decisions:** verify a narrow tool interface under the existing subscription before any live Supabase adapter. Owner supplied screenshot of private SI6 Gateway Test deployment/installation. Screenshot reports synthetic in-memory read/write and local tests only. Current chat exposed exactly two named test tools; actual calls returned SI6_READ_OK, SI6_TEST_ALPHA, SI6_TEST_BETA respectively. This proves installed interactive tool access and accepted synthetic values, not persistent writes, independent security boundary testing, secrets management, live database connection or actual scheduled execution. No invalid-input call made against live plugin; local rejection reported in screenshot only.
**Actual actions:** created independent one-time synthetic-only ChatGPT diagnostic, scheduled 02:52:56 Toronto. Creation confirmed; execution pending. Task restricted to the two existing private plugin tools, no Supabase or other service calls, real feedback, credentials, settings changes or paid operations. Owner-side Sites deployment is reported in screenshot; no additional hosting deployment initiated here. No database/code changes, paid API, new CI or changes to formal tasks. Production main unchanged: true. Adaptation remains paused.
**Next / limits:** inspect actual scheduled read and bounded write results, including approval behavior. If successful, verify Sites supported secure server-side credential storage and authenticated plugin caller enforcement before implementing a minimal adapter around existing weekly/daily RPC. Keep real feedback exclusively in Supabase and authorized ChatGPT analysis context, never persistent Site storage or GitHub. Do not grant admin access to automated task or add a new database. If secure credential handling or unattended authorization cannot be verified within existing plan, stop at capability gate. No full loop acceptance yet.

### DEV-020K scheduled acceptance result / next capability gate (2026-12-08)
**Actual scheduled result:** one-time task recorded completed, run_id 0765495e-6bb8-8322-b73b-e771b408eb8a matches latest_result. Scheduled 07:52:56 UTC; recorded start 07:52:19.638694 UTC and completion 07:52:41.213612 UTC (earlier than scheduled timestamp; do not infer precise scheduling guarantee). Run report records read_fixed_test_value -> SI6_READ_OK and write_and_read_test_value(SI6_TEST_BETA) -> SI6_TEST_BETA, strict matches, requires_user_action=false. Synthetic in-memory only; no durable database write, credential or actual feedback. No new test task initiated this turn.
**Decision / next:** reuse existing private Site and existing machine client/RPC interfaces. Official Sites documentation (https://help.openai.com/en/articles/20001339-creating-and-using-chatgpt-sites) documents server runtime secrets/environment settings; plugin update workflow documented at https://help.openai.com/en/articles/20001547-hosting-a-plugin-with-chatgpt-sites. Actual Site-specific secret injection, outbound HTTPS and authenticated MCP access still need verification. Begin with a non-sensitive synthetic server-side secret probe and an HTTPS request to the dedicated Supabase origin without credentials, returning booleans/status only; no actual owner records or provisioning before this gate. Current chat exposes installed probe tools but not Site editor/deployment or secret configuration. Owner must use existing Site editor; no new Site or service. Never paste real secrets in prompts, source or logs. After safe runtime verification, bind only distinct non-owner weekly/daily scoped identities using existing migration 006 and validate real denied cross-scope calls; keep adaptation paused until actual acceptance. No production merge, code change, database mutation, recurring task change, paid operation or new service initiated. Production main unchanged: true.

## 2026-12-08 — DEV-020L: Private gateway runtime acceptance
**Goal / decisions:** validate server-side secret injection, credentialless HTTPS reachability to the dedicated SI6 Supabase project, and authorization enforcement on the existing owner-private Site MCP endpoint. Retained the two synthetic test tools. Their outputs report status only. The read runs a bounded HTTPS HEAD request to the Data API root with no credentials, payload or redirect following. The Worker requires an authenticated Sites caller identity and relies on the Sites gateway for authentication and owner access policy.
**Changes:** private Site source commit `594707783a25aa2373e277f5457e7ffaa984af91` updated `worker/index.js` and appended the Site's `docs/DEV_LOG.md`. Configured two redacted Sites runtime entries using a generated synthetic marker and the existing target project origin. No environment values, identity details or credentials recorded here.
**Actual tests:** private deployment succeeded using environment revision 1. Sites access metadata confirmed one allowed account and no groups or editors. Authorized live plugin read reported fixed read, caller identity and synthetic secret PASS. Supabase returned HTTP 401 to the credentialless server-side probe, proving HTTPS reachability only. Both allowed in-memory write/read values returned PASS through the installed plugin. Direct live unauthenticated POST requests for discovery, tool listing, read and write returned HTTP 401. An unauthenticated request with a forged identity header also returned HTTP 401. Local artifact and Worker checks covered missing and malformed bindings, response redaction, invalid arguments and transport failures.
**Next / limits:** database authentication, table access, cross-scope denial and scheduled execution were outside this gate. Keep adaptation paused until separately authorized least-privilege weekly/daily verification. No database or schema changes, new services, paid APIs, purchases, production main updates or formal schedule changes.

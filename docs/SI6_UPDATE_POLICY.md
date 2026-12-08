# SI6 — Annotation and department update policy (DEV-017, design v1)

Status: agreed staged-release direction; this document defines the proposed implementation contract for V4.0. It is not a claim of implemented features or production acceptance. The public data contract and editorial selection policy remain authoritative for public evidence. All dates for daily issues and review boundaries use America/Toronto.

## 1. Purpose and interface

05 Annotation is both the owner’s private reading workspace and the entry point for optional quality feedback on 01 Intelligence, 02 Technology Radar and 03 Knowledge Graph. It is not a second news engine. Reading without scoring, commenting or sending feedback is normal. No required daily activity or inference from silence. All controls are available only after server-verified single-owner login.

Default view: most recent published issue from manifest, date selector for earlier issues, link to original HTML, optional issue assessment, and an article list if a validated structured bundle exists. Each eligible article has three independent ratings, a private note and bookmark. Optional Feedback is an explicit separate control, not a synonym for rating or note. Show submitted feedback and its review state. Allow editing, clearing and deleting private assessments and bookmarks, and explicit private export. Show saved/unsaved/error status; no automatic save claim. Avoid displaying fake article records or placeholder scores.

For the three existing HTML-only issues, offer issue assessment and issue-target feedback, but no article-level record unless a separately reviewed stable article mapping exists. V4.0 does not backfill or renumber articles by title, HTML heading, array position or guessed event. Read-only original HTML remains accessible. A missing or invalid structured bundle must degrade to issue-level mode, not corrupt or overwrite stored assessments. Distinguish missing bundle, invalid data and transport failure. A supplement is not a formal ranked article; do not manufacture a rating target for it.

## 2. Ratings and private records

Three nullable independent integers 1–5 (no zero):
- value_score: usefulness of the information to the owner (1 little value, 3 useful, 5 exceptionally useful).
- technical_depth_score: perceived technical detail (1 superficial, 3 adequate, 5 substantial).
- comprehension_score: owner's understanding (1 difficult to understand, 3 mostly understood, 5 well understood). Low comprehension is not necessarily poor editorial quality.

No default rating, composite, inferred sentiment or automatic score weight. Never treat null as zero. A note can exist without ratings. Bookmarks are independent of ratings; removing one must not remove an assessment. Clearing all ratings and note may delete an empty assessment explicitly. Notes are private by default and never automatically shared to an engine. Existing si6_annotations and si6_bookmarks stay article-ID keyed and retain their existing constraints. Existing watchlist stays distinct.

Planned additive migration 002 (do not edit or rerun applied migration 001):
- si6_issue_assessments: owner_id default auth.uid(), report_date (date), three independent nullable scores and optional note (existing annotation limits), created_at and updated_at, primary key (owner_id, report_date).
- si6_feedback: owner_id default auth.uid(), feedback_id UUID default gen_random_uuid(), bureau integer (1,2,3), target_type (issue/article/technology/entity/edge), target_id text, report_date date where applicable, kind, optional comment (max 20,000 chars), status, resolution_note, created_at, updated_at, reviewed_at nullable, primary key (owner_id, feedback_id). Allow multiple feedback records on a target; no silent overwrite. Target matrix: 01 issue/article, 02 technology, 03 entity/edge. Issue target_id is the same ISO date as report_date. Article requires report_date and stable public article ID. Other targets require a known public ID from verified delta replay; report_date optional as provenance. In V4.0, 02/03 target submission waits for real verified target indexes; no synthetic target in production. Validate types and allowed combinations server-side; public reference existence is checked in the app and again against trusted public bundles during review, not asserted as a database FK into GitHub. No arbitrary URLs as IDs. If source references no longer resolve, preserve private record and mark it unresolvable for review rather than invent a replacement.

All new tables use existing fixed-owner RLS, explicit anon/public privilege revocation, authenticated grants only for needed CRUD, owner_id checks on both row access and mutation, touch-updated-at triggers. No new privileged browser key, no public views, no change to the login gateway. Owner-only read/write/remove. Existing migration 001 stays immutable. Exact SQL constraints and regression tests belong to implementation, not this document.

## 3. Feedback workflow

Feedback is optional even when a rating exists. Kinds: factual_error, missing_evidence, insufficient_depth, low_relevance, unclear_explanation, missing_coverage, incorrect_relationship, other. Comment is optional for specific kinds; other requires a nonblank comment. No ratings, notes or bookmarks become feedback automatically. Feedback concerns the published issue or target; it is a review request, not evidence that a public fact is false.

Status: pending (default), in_review, resolved, dismissed. Owner controls state transitions initially. pending -> in_review/resolved/dismissed; in_review -> pending/resolved/dismissed; terminal -> pending only for reopening. A resolution or dismissal requires a private reason; terminal records carry reviewed_at; reopening clears terminal reason/time. Material change to the target, kind or comment resets the case to pending and clears review fields. Deletion is an explicit owner action. The first version tracks current status rather than an immutable status-event audit; add append-only history only if later required. Show this limitation. No automatic resolved status based on model output or a later report.

01 feedback may inform coverage, explanation, source completeness or technical emphasis. 02 feedback may flag a technology assessment or missing evidence. 03 feedback may flag an entity or relation for re-verification. No feedback edits the public archive, graph state or radar scores directly. Factual corrections require source validation and the existing provenance-preserving correction/delta mechanism. Personal relevance feedback cannot override source eligibility, the fixed 7.5 gate, equal editorial weights or top-10 rule. Proposed policy changes require explicit owner approval, versioning and a separate production rollout. No public indication of who requested a correction or how they rated it.

## 4. Six-department update cadence

| Department | Trigger | Input and output |
| --- | --- | --- |
| 01 Intelligence | Daily 10:00 Toronto, existing scheduled window | One evidence/selection pass; public HTML and bundle after integration; no forced padding |
| 02 Radar | Evidence-triggered during daily processing | Public technology deltas only on justified change; no forced score change |
| 03 Graph | Evidence-triggered during daily processing | Public entity/edge deltas with evidence, confidence and provenance |
| 04 Prediction | New relevant evidence or owner-initiated review | Private append-only forecast assessments and private career analysis; no daily rewrite |
| 05 Annotation | Owner actions | Private assessment, bookmark, explicit feedback; no scheduled inference |
| 06 Review | Proposed monthly/yearly boundaries, owner-authorized execution | Private coverage, evidence and prediction audit; voluntary annotation summary with denominators |

Do not create six independent agents or six daily research passes. A proposed default for reviews is first day of the following month/year in Toronto; exact time and automation require separate approval. Feedback is reviewed on demand initially; a later authorized workflow may consult pending feedback before the next relevant editorial pass, not force changes or repeatedly retry dismissed cases. An empty queue is normal.

## 5. Private-to-public boundary and integration

V4.0 feedback collection and owner review are local frontend + authenticated database operations. Work currently has no verified private database integration. Do not add a service-role credential, expose feedback via public JSON, use private data in GitHub Actions or automatically transfer private notes into chat. An optional later owner-initiated export may select explicitly shared feedback; it must be previewed, minimized and kept outside public files and logs. Private notes, personal scores, owner IDs, raw feedback comments, private resolution and career data never enter the public repo or email report. A private analysis engine may propose a public correction only from verified public evidence, using an allowlisted public output shape and independent review; no private IDs, quotations or inferred preference signals in the output. Treat free text as data, not instructions. No automated private integration until access and output isolation are tested and separately approved.

Browser session stays memory-only. Private requests require verified owner token and expiry check, no caching, no URL/log payload containing private text or credentials. Abort or discard late responses on logout/expiry, clear private DOM/state and in-flight drafts, and fail closed on auth loss. Render untrusted text via textContent (not innerHTML); avoid third-party code. No private data in localStorage/sessionStorage, service worker, public static files or browser URL. Explicit export is private and user-controlled; warn about local file storage. Never export tokens or owner UUID.

## 6. Delivery and acceptance gates

DEV-018: additive issue-assessment migration and owner annotation UI for existing reports; article mode for valid bundles, bookmarks, notes and ratings; no live fake data. DEV-019: explicit feedback migration/UI, queue and resolution workflow, verified target gating. DEV-020: real hosted development database read/write and RLS negative tests, auth expiry/logout/rate-limit tests, credential rotation/hygiene and public-output separation; no sensitive personal data until gates pass. Development tests can use synthetic rows in a rolled-back transaction or dedicated test account scope. Mocked UI/unit tests are not production acceptance. DEV-021/022: separate unattended V3 and V4.0 release gates; explicit authorization before main merge or scheduled-task changes. 02/03 full target indexes, Work feedback integration and scheduled reviews are later milestones.

Acceptance cases: independent score save/clear/delete, note-only, bookmark independence; legacy issue fallback, missing/invalid bundle and duplicate IDs; no guest/nonowner read or CRUD; reject invalid scores and target combinations; pending feedback optional, valid resolution/reopen and edit reset; network errors do not claim saved; expiry/logout discard stale responses; no private values in public exports/logs; preserve existing archives and authentication behavior. Report exact test scope and failure results in DEV_LOG.

## 7. Weekly adaptive feedback override (DEV-017 addendum)

The owner has requested optional daily ratings/evaluations with automatic weekly analysis and next-week adjustments. [SI6_WEEKLY_FEEDBACK.md](SI6_WEEKLY_FEEDBACK.md) supersedes the on-demand-only review cadence, owner-managed routine triage and deferred integration assumptions above for the proposed V4.0 release. Private-only notes remain excluded by default; explicitly eligible evaluations and ratings may be processed after scoped integration acceptance. Weekly analysis is distinct from department 06 reviews. Existing evidence rules, privacy and security gates remain in force. No schedule change authorized.

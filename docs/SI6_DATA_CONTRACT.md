# SI6 — Data and access contract (V4.0 / schema 1.0)

Silicon Intelligence 6 / 矽情六处. One shared intelligence engine; single-owner access. This document contains design rules only, not personal data.

## 1. Boundaries

| Department | Anonymous | Owner |
| --- | --- | --- |
| 01 Intelligence | Read public reports | Read + private interactions |
| 02 Technology Radar | Read public technology states | Read + private watchlist |
| 03 Knowledge Graph | Read public evidence-based relations | Read + private annotations |
| 04 Prediction & Career | No private records | Full prediction ledger and career implications |
| 05 Annotation | No private records | Optional independent ratings and notes |
| 06 Review | No private records | Monthly and annual review |

GitHub Pages is the public static frontend. EVERY branch of this public repository is public, not only main. Do not commit private records, credentials, real owner identity, personalized career judgments, private reviews or private forecasts on any branch. No registration, invitation, multi-user UI, roles or social features. Supabase Auth and PostgreSQL with server-enforced row-level security will be provisioned separately. An owner UUID fixed by trusted setup is required in policies in addition to authentication; authenticated alone is not authorization. The frontend may contain only the public URL and publishable key, never a privileged key. Login hiding is not security.

Existing public V2 reports contain general conditional technical outlooks; those remain public for compatibility. Department 04's persistent forecast ledger, evaluation history and personalized implications are separate, private data. No inference from public reading behavior or private annotations is exposed.

## 2. Public files and daily production

- `index.html` is the portal only: brand, six department links grouped 01–03 public and 04–06 restricted, and latest report preview. `intelligence.html` contains the latest report, searchable archive and report methodology. `radar.html` and `graph.html` are separate public department pages. Restricted departments retain the password gate at `owner/index.html?bureau=...`. All report links remain at the existing root-relative-to-page `reports/YYYY-MM-DD.html` paths. No private data on the portal.

- index.html, manifest.json and reports/YYYY-MM-DD.html retain their paths; preserve all historical report files and manifest fields. Keep edition values compatible with the existing site.
- intelligence/YYYY-MM-DD.json: one daily public bundle validated against schemas/public-daily-v1.schema.json. It is the source for the day's report, technical changes and graph changes. Daily publication will be extended only after production acceptance.
- Optional future public derived index: intelligence/index.json (dates and bundle paths). Generate from published bundles, not from private records.
- Radar and graph use replayable per-day deltas in the public bundles. The front end may read cached derived snapshots generated deterministically from deltas; snapshots are not independent evidence.
- A successful report may have fewer than 10 qualifying events. A failed or empty run must not publish an empty formal bundle. No invented example rows in production.
- Old HTML without a bundle remains readable. Do not convert historical claims into verified structured facts without separately checking evidence and provenance.
- Keep source, article, event, technology, entity and edge IDs stable. Use lowercase ASCII identifiers with type prefix, e.g. a-YYYYMMDD-01, s-YYYYMMDD-01, event-..., tech-..., company-..., edge-... . Never reuse or renumber an ID. An event keeps its ID on substantive follow-ups; each new report article has a new ID. A corrected record must retain provenance; do not silently change a fact.

## 3. Validation beyond JSON Schema

Validate strict JSON, formats, unique IDs, chronological order, references and public/private separation before write. Report date and path must match Toronto scheduled date. Window ends at 10:00 Toronto local time; start is 24 elapsed hours earlier (DST explicit). Formal articles are the globally ranked Top 10 where the unrounded equal-weight average of engineering innovation, architecture impact and data completeness is >= 7.5. Categories are descriptive only; no quotas. Formal article IDs and event IDs must be unique, ranks contiguous in selection order, and count equal to report.count. Recompute scores from dimensions and require exact agreement with total_tenths; do not trust supplied rank or total. Run scripts/select-intelligence.mjs before generating the daily report. Preserve selection audit for review outside the public bundle; never publish rejected candidates as formal news. A supplement is unranked contextual reading, not an extra news item. See docs/SI6_EDITORIAL_POLICY.md. Supplements do not count. A formal article needs a referenced qualifying source, with a verified first-publication timestamp in (start,end] or a verified material update timestamp in that interval and an explanation of what changed. A date without a reliable time is not sufficient for formal eligibility. The author or event date can be unknown. Historical/background sources do not qualify. An item's own qualifying source must occur in source_ids; supplements have a null qualifying source. Cross-report references require known IDs from prior bundles. References to absent objects are errors, not invitations to invent objects. All public claims, analysis, links, and graph/radar deltas require review for confidential or personal information before publication. Use source IDs in the evidence fields; no raw source text or paywall guesses.

Graph: new nodes must have a stable identity; use aliases for name variants. Directed edges carry typed relation, evidence, fact/inference classification, confidence and explanation. Competes-with can be undirected. Supplier relations require specific supporting evidence. No causation inferred solely from co-occurrence. Update/retract through dated delta history; do not erase earlier claims. A node description change also remains attributable to the daily bundle. Replay deltas by date; unknown endpoints or invalid operations reject the update.

Radar: use scoped technologies (a technology may mature differently by workload or process). The technology_id denotes that scoped technology and points to a technology node. Numeric scales 1–5 are ordinal, not measured probabilities. null = insufficient evidence. Maturity: 1 concept; 2 prototype; 3 validation/sample; 4 early commercial deployment; 5 established scale. Momentum: 1 stalled, 2 slow, 3 incremental, 4 accelerating, 5 major validated advances. Adoption: 1 none demonstrated, 2 experimental, 3 pilots, 4 early production, 5 widespread in defined market. Feasibility: 1 fundamental unresolved barriers, 2 major engineering gaps, 3 validated in restricted conditions, 4 practical in target conditions, 5 proven repeatable implementation. Impact: 1 narrow, 2 limited, 3 meaningful, 4 broad, 5 structural. Evidence quality: 1 preliminary, 2 limited, 3 credible with scope limits, 4 strong primary or independently corroborated, 5 repeated independently verified evidence. These are rubrics, not default scores. Update only when evidence justifies a state change; record reason, source and confidence. Do not use news volume as maturity.

## 4. Private logical records (implementation in protected database, not in GitHub)

All private records carry owner_id (authenticated fixed owner UUID), created_at and updated_at as appropriate. Owner access enforced in the database for every select/insert/update/delete; deny anonymous and all other authenticated UUIDs. Only allow a trusted provisioning step to set the owner identity. Do not expose private data in public HTML/JSON, build artifacts, logs or Git history.

- annotations: article_id, independently nullable integer value_score, technical_depth_score, comprehension_score (each 1–5), optional note, timestamps; unique owner_id + article_id. None of the three ratings is required. No rating != 0 or negative feedback. Allow clearing each value, editing, deleting and exporting. Do not average the three dimensions into one preference score.
- bookmarks: owner_id + article_id unique, created_at.
- watchlist: technology_id or a typed public entity reference, optional private note, timestamps.
- predictions: prediction_id, immutable original statement, proposed_at, target_date, scope, assumptions, mechanism, verification metrics/thresholds and falsifiers, initial confidence, linked evidence and article IDs. Never edit the original to match later evidence.
- prediction_updates: append-only update_id, prediction_id, timestamp, evidence refs (public source IDs/links or separately protected evidence), rationale, current confidence, state. States: proposed, monitoring, supported, weakened, validated, refuted, partially_validated, inconclusive. Terminal outcomes require original test criteria and evidence; append corrections rather than overwrite.
- career_insights: prediction links, date, potential skill/role implications, supporting evidence, limitations, action recommendations. Separate technology signals from verified hiring demand. Personal content remains private.
- reviews: owner + period_type (month/year) + period_start unique; period_end, report version, source bundle IDs, coverage and missing periods, review content, prediction audit and annotation coverage. Store revisions with provenance.

Prediction-related updates are conditional on new evidence, not a daily full rewrite. The private ledger is not automatically readable by Work until a separate least-privilege integration or explicit export/import is implemented and tested.

## 5. Review

Monthly: summarize technical changes, radar transitions, graph evidence, updated predictions, watchlist, career implications and voluntarily supplied ratings/notes. Annual: synthesize across the year's monthly reviews and bundles; audit original predictions against dated evidence, show denominators, exclusions, partially validated and inconclusive separately. Accuracy denominator must include only resolved, evaluable forecasts under a stated rule, with coverage disclosed. Missing ratings stay missing. No individual feedback automatically inferred from absence. Reviews use existing data first; additional research only for evidence gaps.

## 6. Rollout and cost

No independent model agent per department. Generate the daily evidence and analysis once; derive browser search, filtering, charts, annotation storage and graph rendering in normal code. Review monthly/yearly; forecast and radar updates evidence-triggered. Model costs are not measured yet. Academic radar is a separate project; RAG is not in scope.

Development branch si6-dev; main and existing scheduled delivery remain untouched until end-to-end V3 delivery succeeds, data and authentication checks pass, and the owner approves production integration. Validate guest and owner permissions with real requests, not only the UI. Supabase provisioning, password creation, actual persistence and model integration are later steps. No password needs to be shared with ChatGPT.

## 7. Annotation and feedback extension (DEV-017)

See [SI6_UPDATE_POLICY.md](SI6_UPDATE_POLICY.md) for the V4.0 implementation contract for optional issue-level assessments, existing article-level ratings and bookmarks, explicit private quality feedback, target validation, six-department cadence and private-to-public review boundaries. This is an additive design; migration 001 and existing data constraints remain unchanged. HTML-only issues support issue-level assessment without invented article IDs. New tables and real persistence require implementation and acceptance; no private integration or production scheduling is authorized by this document.

## 8. Relationship explorer presentation and planned extension (DEV-017 addendum)

See [SI6_GRAPH_DESIGN.md](SI6_GRAPH_DESIGN.md) for the approved dual-network presentation: Technology Graph and Industry Graph, searchable term index and synchronized highlight, local graph, explicit multi-role company connections and cross-view links. Both views use one canonical evidence graph. The industrial_role/has_role and additional relationship/topic semantics are planned versioned extensions, not currently accepted by public schema 1.0.0. Do not emit them into v1 bundles. Existing public evidence, ID, provenance and private-data rules remain unchanged.

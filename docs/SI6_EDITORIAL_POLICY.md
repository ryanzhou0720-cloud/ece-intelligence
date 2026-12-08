# SI6 editorial selection policy — v1

## Hard rule
Score each candidate on engineering innovation, architecture impact and data completeness, each 1–10 with at most one decimal. Equal weights (initial design choice). Compute the exact sum of tenths; the composite equals total_tenths / 30. A candidate must reach total_tenths >= 225 (mean >= 7.5) before any display rounding. Rank eligible candidates globally, deduplicate event IDs, retain at most 10. Do not enforce the former 3+3+4 category quotas. Display the rank in descending order and report shortfall. No padding with old stories. If zero qualify, follow the existing anomaly-notification workflow and do not publish an empty formal issue.

## Scoring rubric (use the same anchors every day)
| Range | Engineering innovation | Architecture impact | Data completeness |
| --- | --- | --- | --- |
| 1–2 | No technical increment; marketing/repetition | No demonstrated architecture relevance | Claims unsupported or unverifiable |
| 3–4 | Minor implementation change or routine business update | Narrow or indirect engineering relevance | Basic announcement, important facts missing |
| 5–6 | Useful incremental improvement with limited novelty | Local subsystem relevance; limited generality | Reliable facts but major quantitative or validation gaps |
| 7–8 | Substantive new design, process, method, or engineering capability | Material system, RTL, memory, interconnect, PPA or design-flow implications | Reliable evidence, meaningful technical details and appropriately qualified metrics/conditions |
| 9–10 | Major demonstrated advance against an important baseline | Broad or structural design implications with convincing evidence | Strong detailed primary or independently corroborated evidence, clear scope, baseline and limitations |

Assign a short evidence-linked rationale for EACH dimension. Do not award points for hype, company size, unsupported claims or number of articles. An unavailable numeric metric is not invented; missing evidence affects completeness according to what is needed to substantiate the claim. For a policy or industry story, relevant verifiable facts can support completeness without fabricated chip benchmarks. No forced score inflation or rescore simply to fill the issue. The gate and order are deterministic given the same ratings, but the technical ratings themselves remain reasoned judgments, not objective measurements. These editorial scores are independent of optional private 1–5 user annotation ratings.

## Pipeline
Research across approved sources; verify timestamps, facts, source eligibility, novelty against prior reports, and stable event identities. Assign all candidate ratings and rationales using verified evidence. Pass candidate list to the selection program before producing final reports; render the retained records once and reuse the same set/order for HTML, JSON and email. Excluded stories do not appear as additional daily articles. Historical material may be cited as clearly marked context only. The selection program checks required research metadata, not the truth of external claims. The research engine must actually verify all metadata and never mark flags true without evidence.

Input JSON shape:
- window: start and end offset-aware ISO timestamps, exactly 24 elapsed hours, ending at 10:00 Toronto time.
- candidates: array of objects with stable id, event_id, category (essential/frontier/industry), verified, allowed_source, material_novelty (explicit booleans), evidence_urls (verified links), window_basis (first_publication or material_update), published_at / updated_at (as applicable), new_development (required for updates), ratings and rationale objects (three dimension keys above in snake_case).
- Additional fields may be retained in selected records; do not include personal information.
- Ties: higher data completeness, then architecture impact, then engineering innovation, then lexical stable article ID.
- Output: selected records with rank, exact total_tenths, numeric score, count and shortfall; audit includes excluded IDs, scores and rejection reasons. Retain the audit in an appropriate nonpublic workflow log; only selected records feed the public report. No automatic claim of source validation.

Run:
```sh
node scripts/select-intelligence.mjs candidates.json selection.json
node tests/select-intelligence.test.mjs
```
For each selected formal article in the public bundle, set editorial_score with policy, ratings, rationale, total_tenths and rank from selection output. Display total_tenths / 30 to two decimal places; use exact total for eligibility. Validate that report counts, ranks, event IDs and article set match selection.json before publication. JSON Schema validates structure, not cross-field arithmetic; selection code and publish-time checks enforce the latter.

## Rollout
Development only, si6-dev. Existing V3 scheduled test and production main remain unchanged. Integrate execution of this program into the real Work production flow after V3 and SI6 acceptance. Do not claim that the active daily task already enforces this code. Historical reports remain intact.

## Owner feedback boundary (DEV-017)

See [SI6_UPDATE_POLICY.md](SI6_UPDATE_POLICY.md). Optional owner feedback can request review of evidence, coverage or explanation; private ratings and notes are not automatically engine input. Feedback is neither evidence nor an editorial rating and cannot alter the fixed selection gate, weights, ranking or public radar/graph state directly. Public corrections require independently verified public evidence and provenance. Any change of editorial policy requires separate approval and versioning. Private feedback integration is not yet implemented.

## Weekly adaptive preferences (DEV-017 addendum)

[SI6_WEEKLY_FEEDBACK.md](SI6_WEEKLY_FEEDBACK.md) defines bounded private weekly preference adjustment for research focus and presentation. It does not authorize changes to source eligibility, 24-hour window, weights, exact 7.5 gate, ranking or deduplication, and does not allow private data in public output. Daily policy consumption and weekly integration require actual scoped-access and scheduled execution acceptance before activation.

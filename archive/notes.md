# Historical submission and quality audit

The original 2025 Masterschool project used PostgreSQL to assign customers to a reward hypothesis. The original master SQL is preserved in this folder for traceability, not recommended for reuse as-is.

The historical assignment export contains 5,998 unique users. Its segment counts match the original executive summary, segment sizes, assignment-with-drivers and wide lift export. All 50 top-ranked QA rows match their original assignment. Other supplied snapshots (the standalone segment profiles and heatmap) use different segment counts, so they are excluded rather than blended into a single analysis.

The review of the original session snapshot identified:
- 49,211 unique sessions and 5,998 eligible users.
- 610 cancellation events across 595 users. The original cancellation filter removed 1,213 rows related to cancelled trips, including every cancellation event, before computing the cancellation-rate driver. The supplied historical driver export therefore contains a cancellation rate of zero for every user.
- Integer division in min–max scaling of booking counts could compress values to zero or one in PostgreSQL.
- Descending PostgreSQL ranks can place NULL values first without an explicit NULLS LAST clause.
- Excluding zero checked bags biases bag averages upward.

The audited rerun computes cancellation behavior before exclusions, fixes floating-point scaling, ranks missing scores last and excludes unavailable candidates, and retains zero checked bags for booked flights. It additionally uses valid booked-flight distances for flight savings and explicit handling for missing data. Results differ from the historical output; the two runs are labelled separately.

The original database was not contacted. The audited query was executed locally on the original authorized joined session export via SQLite. This portfolio adaptation and its reproducibility/quality review were prepared with AI assistance in December 2026; the 2025 source analysis and reported outputs remain separate.

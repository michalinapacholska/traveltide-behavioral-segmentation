# TravelTide | Customer Behavioral Analysis & Segmentation

**Masterschool Data Analytics mastery project (2025) • Portfolio quality audit and reproducibility update (December 2026)**

## Research question

Can observed booking and browsing patterns be used to create interpretable customer groups and formulate personalized reward hypotheses for an online travel platform?

The goal is to support customer retention through a targeted rewards program. Rather than assuming that a customer prefers a particular benefit, the project uses behavioral proxies to propose a benefit for future experimental validation.

## Original mastery project brief

TravelTide is a simulated online travel-booking business whose marketing team wants to address weak customer retention. The business hypothesis is that personalized invitations highlighting the reward most relevant to each customer could improve rewards-program enrollment and, eventually, repeat booking.

The original four-week assignment asked the analyst to investigate whether the available behavioral data supported five proposed reward hypotheses, group eligible users, assign each user one likely preferred perk, and communicate the evidence and limitations to the Head of Marketing.

| Project phase | Evidence in this repository |
|---|---|
| Exploratory data analysis | Four-table PostgreSQL source, session-level extraction, cohort selection and quality checks |
| Feature engineering | Customer-level aggregation of booking, discount, cancellation and trip characteristics |
| Segmentation | Five interpretable reward-affinity indices, relative ranking, one assignment per eligible user and segment profiles |
| Communicating results | Executive-level findings, charts, separately labelled historical and audited results, and a proposed validation experiment |

The course introduced K-means, DBSCAN, PCA and silhouette scores as possible analytical approaches. This implementation uses a business-hypothesis-driven scoring method instead; the repository does not claim that those machine-learning methods were executed or evaluated. The submitted analysis is not a clinical or psychological assessment: it concerns recorded behavior on a travel platform.


## Data and scope

| Measure | Value |
|---|---:|
| Source tables | 4 (users, sessions, flights, hotels) |
| Unique sessions in cohort | 49,211 |
| Unique eligible users | 5,998 |
| Observation window in supplied snapshot | January–July 2023 |
| Eligibility | At least 8 sessions after January 4, 2023 |
| Candidate reward categories | 5 |

The original educational case study was developed in PostgreSQL and included exploratory analysis in Tableau. According to the original data dictionary, the session table captures only sessions with at least two clicks; the results therefore cannot represent all platform visits. The reproducibility update runs SQL locally against the original joined session export. Row-level data are not included in this repository because the supplied files contain identifiers, dates and demographic/location information. Only aggregate outputs are shared.

## Methodology

1. **Cohort definition and validation:** identify eligible users; verify unique sessions and user coverage.
2. **Data cleaning:** exclude cancelled trips from spend and completed-booking calculations while preserving cancellation events for behavioral features; repair invalid hotel-night values where dates permit.
3. **Feature engineering:** derive discount flag shares, savings per kilometer, checked bags, party size, long-haul share, cancellation event share, booking lead time, hotel nights, booking frequency and bundling.
4. **Normalization:** apply cohort-wide min–max scaling using decimal division; exclude unavailable or constant drivers from the corresponding index. The binary family-status proxy is used in the meal index.
5. **Interpretable scoring:** average available drivers for five reward hypotheses; rank users within each reward using descending scores, then choose the best available relative rank. Ties are resolved alphabetically for deterministic results.
6. **Validation and interpretation:** verify one assignment per eligible user and calculate segment profiles and relative differences versus the cohort mean.

This is a rule-based, rank-driven segmentation, not an unsupervised clustering model or a causal prediction of preference.

## Audited results

![Segment distribution](visualizations/segment_distribution.png)

| Proposed reward | Users | Share |
|---|---:|---:|
| Exclusive discount | 1,511 | 25.2% |
| Free checked bag | 1,359 | 22.7% |
| Free hotel meal | 1,281 | 21.4% |
| Free night with flight | 1,058 | 17.6% |
| No cancellation fees | 789 | 13.2% |
| **Total** | **5,998** | **100.0%** |

Shares are independently rounded. Each user receives exactly one proposed reward.

![Relative behavioral profiles](visualizations/behavioral_profiles.png)

Examples of descriptive patterns in the audited segments:

- **Exclusive discount:** the mean flight discount flag share is 25.9%, compared with 17.1% across the cohort.
- **Free checked bag:** the mean checked-bag count is 0.70, versus 0.58 across users with available flight measurements.
- **Free hotel meal:** average hotel-night metric is 4.31 versus 3.86 across users with available hotel measurements; family status is also a driver.
- **Free night with flight:** the mean bundled-booking share is 43.1%, versus 24.1% overall.
- **No cancellation fees:** mean session-level cancellation event share is 7.36%, versus 1.24% overall; mean lead time is 28.19 days, versus 13.24.

These within-sample differences describe the same drivers used to construct the segments. They are **not independent evidence** that users prefer the proposed rewards or that a reward will increase retention.

## Quality review: historical vs. audited results

The 2025 report and its final assignment export agree on all five historical segment counts. The original cancellation filter, however, removed every observed cancellation before the cancellation feature was calculated. The corrected pipeline preserves 610 cancellation events across 595 users for that feature, fixes integer min–max scaling and missing-score ranking, and treats zero checked bags as observed zeroes rather than missing data. Additional details are documented in [the audit notes](archive/notes.md).

The revised results above were calculated independently from the supplied source session snapshot, not inferred from the historical report. The original counts are preserved in [historical segment summary](results/historical_segment_summary.csv), without combining inconsistent intermediate exports.

**Technical validation:** 49,211 eligible sessions, 5,998 unique eligible users, 5,998 unique assignments, zero duplicate assignments, zero missing assignments.

## Next steps: experiment design

Run a randomized test within each proposed segment comparing an invitation highlighting the assigned perk against a generic invitation, with equivalent offer availability and eligibility rules. Pre-specify rewards-program enrollment as the primary near-term outcome; measure repeat booking and retention over a defined follow-up window (for example 30, 60 or 90 days). Track revenue per eligible user, reward cost and margin as business guardrails. Assess incremental effects with uncertainty intervals, and monitor segment stability and missing-data coverage before deployment. These are proposed future measurements, not outcomes observed in the supplied dataset.

## Reproduce the analysis

Requires Python 3.10+, SQLite 3.35+ with SQL math functions enabled, and an authorized copy of the prejoined TravelTide session CSV. The input file is intentionally not distributed. Required fields are declared in the analysis script; the original schema is shown in the archived PostgreSQL query.

```bash
pip install -r requirements.txt
python analysis/run_analysis.py --input /path/to/authorized_session_export.csv
python analysis/make_figures.py
```

The analysis loads the data into an in-memory SQLite database and writes only aggregate outputs. It validates assignment uniqueness, cohort coverage and feature ranges. The included current results were generated using the supplied April 2025 export. No database credentials are required.

## Repository

| Path | Purpose |
|---|---|
| `sql/01_segmentation.sql` | Executable audited SQL pipeline |
| `sql/02_validation.sql` | Supplemental SQL validation queries |
| `analysis/run_analysis.py` | Local CSV loading, SQL execution, aggregate reporting and QA |
| `analysis/make_figures.py` | Reproducible charts from aggregate results |
| `results/` | Audited summaries, profiles, descriptive differences and validation; separately labelled historical counts |
| `visualizations/` | Portfolio-ready figures |
| `archive/` | Original PostgreSQL logic and documented quality review |

## Limitations and responsible interpretation

- This educational dataset and cohort focus on engaged users; the results may not generalize to infrequent or new users.
- The cancellation measure is the share of sessions with a cancellation flag, not a trip-level probability. Discount flags are behavioral proxies, not direct measures of preference.
- Missing flight/hotel features reflect different booking histories. Per-feature coverage is documented in the validation summary; averaging available drivers can influence comparisons.
- Min–max scaling is outlier-sensitive; test alternative scaling, weights, feature definitions and rank rules before applying the method.
- Family status is a potentially sensitive demographic proxy. Assess its necessity and fairness, including an alternative segmentation without the proxy.
- Nothing in the data demonstrates causality. A randomized experiment is required to evaluate reward impact.

## Author

Michalina Pacholska — Data Analyst with an academic background in Business Psychology.

Original 2025 Masterschool project; portfolio refactor and quality audit with AI assistance, December 2026.

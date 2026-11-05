# Task 13 part 0 — coverage check of the audit interval: analytic vs bootstrap (1,000 draws)

Reviewer decision 2026-11-05. One look at the locked test labels: `scripts/12d_audit_validation.R`, scope
`audit-validation`, counted (2nd audit-validation line in `runs/lockbox_access.jsonl`, reason logged before the labels were
read). Run: Norway M3 (`20261023_174449_a87597`, same as task 12). Design per draw: an audit of 1,200 units, stratified by
predicted class, PPS within strata (Poisson), min. 5 per class; draws seed 2..1001. Result file:
`runs/audit_validation/20261105_105123/result.json` (local). Time 454 s. 0 LLM calls.

- **Analytic**: Hajek ratio, linearised Poisson variance, R ± 1.96 SE (the current default).
- **Bootstrap**: Rao–Wu rescaled bootstrap within the design strata, m_h = n_h − 1, B = 500, percentile interval;
  certainty units (π = 1) keep their weight; a stratum with one non-certainty unit is merged with the adjacent stratum in
  the sorted order (1.3 and 1.0 merges per draw on average). Its own seed per draw; the same 1,000 draws as the analytic one.

| population | reference (exact) | interval | coverage (MCSE) | mean width | SE / SD | misses low / high |
|---|---|---|---|---|---|---|
| whole split (99,874 records) | 0.7280 | analytic | **0.946** (0.007) | 0.0528 | 1.01 | 0.023 / 0.031 |
| | | bootstrap | 0.937 (0.008) | 0.0514 | 0.99 | 0.028 / 0.035 |
| auto-coded, score ≥ 0.8 (58,144 records) | 0.9018 | analytic | **0.954** (0.007) | 0.0348 | 1.04 | 0.015 / 0.031 |
| | | bootstrap | 0.953 (0.007) | 0.0345 | 1.04 | 0.016 / 0.031 |

Bias over the draws: +0.0011 (whole split), −0.0004 (score ≥ 0.8).

**Decision rule** (reviewer): the bootstrap becomes the default if the analytic coverage is below 0.95 − 2 × MCSE(0.95)
= 0.936 and the bootstrap's is higher. Analytic 0.946 and 0.954 are both above 0.936 → **the analytic interval stays the
default** (`ROUNDS_DEFAULTS$interval = "analytic"`). The bootstrap is available (`labels.rounds.interval: bootstrap`,
`boot_B`) and is not more conservative here: it is slightly narrower and covers slightly less on the whole split.

**Against task 12:** the 200-draw check gave coverage 0.925 and SE/SD 0.93 on score ≥ 0.8; with 1,000 draws it is 0.954
and 1.04. The 200 draws used seeds 2..201, the same seeds as the first 200 of these 1,000 (per-draw results are not stored, so this is not verified draw by draw; checking it would be another look at the test labels). A 0.925 on 200 draws has a MCSE of about 0.015, so it
was 1.7 MCSE below 0.95 — within chance, not a sign that the interval under-covers.
**Asymmetry:** on both populations and for both intervals, about twice as many intervals lie wholly above the reference
as below it (0.031 vs 0.015–0.028): the estimate's distribution is slightly skewed to the right. Not large enough for the
rule; noted.

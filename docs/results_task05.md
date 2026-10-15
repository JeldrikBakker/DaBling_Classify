# Task 05 results (division-side enrichment ladder)

Full official test split, division **00 excluded**, **83 valid divisions**, weighted to the population (sum 99,874). Codes are the register's 623 four-digit NACE groups (D-B12). LLM enrichment is a one-time division-side cost. Generated from run artefacts.

## 1. Per-run headline metrics and cost

`pred s/1k` = predict-stage seconds per 1,000 documents; `LLM calls/tok/min` = one-time enrichment.

| Method | w-acc | macro-F1 | top-5 | top-10 | pred s/1k | fit s | LLM calls/tok/min |
| --- | --- | --- | --- | --- | --- | --- | --- |
| M0b logreg | 0.7037 | 0.5033 | 0.8934 | 0.9379 | 0.100 | 1666.8 | 0 |
| M1_nb | 0.2705 | 0.1715 | 0.4173 | 0.4686 | 0.050 | 8.8 | 0 |
| M1_nb_maxcode | 0.2840 | 0.1696 | 0.4382 | 0.4886 | 0.091 | 7.6 | 0 |
| M1_stem_maxcode | 0.3327 | 0.2201 | 0.5081 | 0.5724 | 0.094 | 10.9 | 0 |
| M1_notes_maxcode | 0.2976 | 0.1905 | 0.5716 | 0.6718 | 0.075 | 11.8 | 0 |
| M1_notes_incl_maxcode | 0.3205 | 0.2078 | 0.5735 | 0.6671 | 0.101 | 11.4 | 0 |
| M2a_kw_maxcode | 0.3415 | 0.2241 | 0.6347 | 0.7186 | 0.103 | 11.2 | 623 / 647,652 / 55.9 |
| M2a_full_maxcode | 0.3708 | 0.2448 | 0.6424 | 0.7282 | 0.109 | 11.4 | 623 / 647,652 / 55.9 |

## 2. Seen / unseen accuracy (weighted)

| Method | acc (all) | acc seen | acc unseen |
| --- | --- | --- | --- |
| M0b logreg | 0.7037 | 0.8342 | 0.6302 |
| M1_nb | 0.2705 | 0.3519 | 0.2247 |
| M1_nb_maxcode | 0.2840 | 0.3741 | 0.2333 |
| M1_stem_maxcode | 0.3327 | 0.4623 | 0.2597 |
| M1_notes_maxcode | 0.2976 | 0.3810 | 0.2507 |
| M1_notes_incl_maxcode | 0.3205 | 0.4308 | 0.2583 |
| M2a_kw_maxcode | 0.3415 | 0.4410 | 0.2854 |
| M2a_full_maxcode | 0.3708 | 0.4734 | 0.3130 |

## 3. Calibration and coverage

M0b (supervised), M1_stem_maxcode (best lexical) and M2a_full_maxcode (best cosine).

| Method | ECE before | ECE after | Brier before | Brier after | cov@>=95% | cov@>=90% |
| --- | --- | --- | --- | --- | --- | --- |
| M0b logreg | 0.0532 | 0.0110 | 0.1548 | 0.1514 | 0.297 | 0.524 |
| M1_stem_maxcode | 0.0936 | 0.0118 | 0.1851 | 0.1730 | 0.015 | 0.028 |
| M2a_full_maxcode | 0.2131 | 0.0115 | 0.2671 | 0.2169 | 0.000 | 0.000 |

## 4. Ten most confused division pairs (weighted, true -> predicted)

### M1_stem_maxcode (best lexical)

| true->pred | weight |
| --- | --- |
| 68 -> 56 | 2012.4 |
| 64 -> 68 | 817.6 |
| 47 -> 68 | 751.3 |
| 43 -> 33 | 536.6 |
| 46 -> 68 | 483.5 |
| 62 -> 88 | 482.9 |
| 62 -> 58 | 469.5 |
| 43 -> 68 | 469.5 |
| 47 -> 46 | 429.3 |
| 41 -> 43 | 403.0 |

### M2a_full_maxcode (best cosine)

| true->pred | weight |
| --- | --- |
| 68 -> 64 | 2146.6 |
| 47 -> 46 | 1435.5 |
| 68 -> 77 | 1207.4 |
| 68 -> 66 | 992.8 |
| 68 -> 46 | 831.8 |
| 64 -> 68 | 522.7 |
| 68 -> 72 | 483.0 |
| 41 -> 43 | 443.3 |
| 43 -> 46 | 415.9 |
| 47 -> 95 | 402.5 |

## 5. Accuracy by document-length quartile (weighted)

| Length quartile | M1_stem | n | M2a_full |
| --- | --- | --- | --- |
| Q1 (short) | 0.3368 | 2623 | 0.3982 |
| Q2 | 0.3348 | 2405 | 0.3761 |
| Q3 | 0.3708 | 2485 | 0.3880 |
| Q4 (long) | 0.2849 | 2487 | 0.3136 |

## 6. Predicted-division distribution for the 00 records (top-5)

**M0b logreg** (10308 records; 0 -> NA):

| predicted div | N | share |
| --- | --- | --- |
| 68 | 5591 | 0.542 |
| 64 | 3191 | 0.310 |
| 70 |  412 | 0.040 |
| 62 |  227 | 0.022 |
| 47 |  175 | 0.017 |

**M1_stem_maxcode** (10308 records; 444 -> NA):

| predicted div | N | share |
| --- | --- | --- |
| 64 | 2743 | 0.266 |
| 68 | 2592 | 0.251 |
| 86 |  687 | 0.067 |
| 90 |  405 | 0.039 |
| 43 |  393 | 0.038 |

**M2a_full_maxcode** (10308 records; 23 -> NA):

| predicted div | N | share |
| --- | --- | --- |
| 64 | 6044 | 0.586 |
| 68 | 1546 | 0.150 |
| 46 |  417 | 0.040 |
| 66 |  366 | 0.036 |
| 90 |  202 | 0.020 |


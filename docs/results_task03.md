# Task 03 results (for the Cluster 2 Intermediate Report)

All figures: full official test split, division **00 excluded** from every denominator, **83 valid divisions**. Headline metrics are **weighted** to the natural population (subsample weights, sum = 99,874). Bootstrap: division-stratified, B = 1000, seed 1. Generated from stored run artefacts.

## 1. Per-run headline metrics and cost

`predict s/1k` = predict-stage seconds per 1,000 documents on the full valid test. `fit s` = wall time of the whole fit stage; for **M0b it includes the D-B8 cost tuning** on the 100k stratified subsample (chosen cost = 30 for all three variants), so it is not directly comparable to the near-zero cosine fits.

| Method | Text | w-acc | macro-F1 | top-5 | top-10 | predict s/1k | fit s |
| --- | --- | --- | --- | --- | --- | --- | --- |
| M0a majority | act+purp | 0.2031 | 0.0041 | 0.2031 | 0.2031 | 0.0028 | 0.0 |
| M0b logreg | act | 0.6931 | 0.4917 | 0.8817 | 0.9290 | 0.0420 | 2341.7 |
| M0b logreg | act+purp | 0.7037 | 0.5033 | 0.8934 | 0.9379 | 0.0505 | 1666.8 |
| M0b logreg | act+purp+name | 0.7222 | 0.5314 | 0.9053 | 0.9437 | 0.0548 | 696.4 |
| M1_nb cosine | act | 0.2521 | 0.1619 | 0.3868 | 0.4265 | 0.0340 | 4.5 |
| M1_nb cosine | act+purp | 0.2705 | 0.1715 | 0.4173 | 0.4686 | 0.0361 | 8.8 |
| M1_nb cosine | act+purp+name | 0.2713 | 0.1739 | 0.4168 | 0.4693 | 0.0409 | 9.6 |
| M1_nb_maxcode cosine | act+purp | 0.2840 | 0.1696 | 0.4382 | 0.4886 | 0.0449 | 7.6 |
| M1_en cosine | act+purp | 0.0206 | 0.0272 | 0.0251 | 0.0272 | 0.0388 | 8.1 |

## 2. Seen / unseen accuracy (weighted)

Seen = test activity text occurs verbatim in train (D-B1).

| Method | Text | acc (all) | acc seen | acc unseen | seen share |
| --- | --- | --- | --- | --- | --- |
| M0a majority | act+purp | 0.2031 | 0.2797 | 0.1600 | 0.360 |
| M0b logreg | act | 0.6931 | 0.8452 | 0.6075 | 0.360 |
| M0b logreg | act+purp | 0.7037 | 0.8342 | 0.6302 | 0.360 |
| M0b logreg | act+purp+name | 0.7222 | 0.8408 | 0.6555 | 0.360 |
| M1_nb cosine | act | 0.2521 | 0.3299 | 0.2084 | 0.360 |
| M1_nb cosine | act+purp | 0.2705 | 0.3519 | 0.2247 | 0.360 |
| M1_nb cosine | act+purp+name | 0.2713 | 0.3531 | 0.2253 | 0.360 |
| M1_nb_maxcode cosine | act+purp | 0.2840 | 0.3741 | 0.2333 | 0.360 |
| M1_en cosine | act+purp | 0.0206 | 0.0233 | 0.0191 | 0.360 |

## 3. Calibration and coverage (activity_purpose)

Isotonic calibration fitted on dev, evaluated on test. Coverage = share of the weighted population answerable at the stated calibrated-accuracy floor. (Required for M0b and M1_nb; M1_nb_maxcode added as the new standard.)

| Method | ECE before | ECE after | Brier before | Brier after | cov@>=95% | cov@>=90% |
| --- | --- | --- | --- | --- | --- | --- |
| M0b logreg | 0.0532 | 0.0110 | 0.1548 | 0.1514 | 0.297 | 0.524 |
| M1_nb cosine | 0.1731 | 0.0074 | 0.1997 | 0.1561 | 0.002 | 0.002 |
| M1_nb_maxcode cosine | 0.1033 | 0.0058 | 0.1744 | 0.1606 | 0.009 | 0.014 |

## 4. Ten most confused division pairs (weighted, true -> predicted)

### M0b logreg (activity_purpose)

| true->pred | weight |
| --- | --- |
| 64 -> 68 | 1367.2 |
| 46 -> 47 | 779.0 |
| 47 -> 68 | 778.1 |
| 43 -> 68 | 751.2 |
| 71 -> 68 | 603.5 |
| 68 -> 64 | 576.9 |
| 47 -> 46 | 563.5 |
| 46 -> 68 | 510.4 |
| 41 -> 68 | 497.0 |
| 41 -> 43 | 443.3 |

### M1_nb cosine (activity_purpose)

| true->pred | weight |
| --- | --- |
| 47 -> 68 | 1234.2 |
| 64 -> 68 | 1032.1 |
| 47 -> 14 | 804.9 |
| 56 -> 91 | 766.5 |
| 46 -> 68 | 684.9 |
| 68 -> 91 | 576.9 |
| 68 -> 77 | 563.5 |
| 71 -> 68 | 563.2 |
| 43 -> 68 | 523.2 |
| 68 -> 43 | 483.0 |

## 5. Accuracy by document-length quartile (activity_purpose, weighted)

Quartiles of whitespace-token count of the activity_purpose text over the subsample.

| Length quartile | token range | n | M0b acc | M1_nb acc |
| --- | --- | --- | --- | --- |
| Q1 (short) | <=10 | 2623 | 0.7950 | 0.1972 |
| Q2 | 11-19 | 2405 | 0.6952 | 0.2822 |
| Q3 | 20-31 | 2485 | 0.7029 | 0.3325 |
| Q4 (long) | >31 | 2487 | 0.6014 | 0.2824 |

## 6. Predicted-division distribution for the 00 ("Uoppgitt") records

Descriptive only -- these records never enter any metric (D-B7). Top-5 predicted divisions per method (activity_purpose).

**M0a majority** (10308 records with division 00; 0 -> NA/abstain):

| predicted div | N | share |
| --- | --- | --- |
| 68 | 10308 | 1.000 |

**M0b logreg** (10308 records with division 00; 0 -> NA/abstain):

| predicted div | N | share |
| --- | --- | --- |
| 68 | 5591 | 0.542 |
| 64 | 3191 | 0.310 |
| 70 |  412 | 0.040 |
| 62 |  227 | 0.022 |
| 47 |  175 | 0.017 |

**M1_nb cosine** (10308 records with division 00; 870 -> NA/abstain):

| predicted div | N | share |
| --- | --- | --- |
| 68 | 4253 | 0.413 |
| 78 | 1063 | 0.103 |
| 70 |  777 | 0.075 |
| 43 |  665 | 0.065 |
| 32 |  249 | 0.024 |

**M1_nb_maxcode cosine** (10308 records with division 00; 870 -> NA/abstain):

| predicted div | N | share |
| --- | --- | --- |
| 68 | 2475 | 0.240 |
| 77 | 1540 | 0.149 |
| 01 |  975 | 0.095 |
| 43 |  664 | 0.064 |
| 70 |  624 | 0.061 |

**M1_en cosine** (10308 records with division 00; 9978 -> NA/abstain):

| predicted div | N | share |
| --- | --- | --- |
| 49 | 118 | 0.011 |
| 82 |  65 | 0.006 |
| 80 |  28 | 0.003 |
| 64 |  21 | 0.002 |
| 56 |  20 | 0.002 |


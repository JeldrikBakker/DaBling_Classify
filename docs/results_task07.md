# Task 07 results — complete main table, fastText, learning curve

Full valid test, weighted, division 00 excluded, 83 divisions. Cosine (M1*) and M2a/M2c are
label-free; M0b and M3 are supervised. Generated from run artefacts.

## NL-1 — accuracy results (main table)

| method | top-1 | top-5 | top-10 | macro-F1 | seen | unseen |
| --- | --- | --- | --- | --- | --- | --- |
| M0a majority | 0.2031 | 0.2031 | 0.2031 | 0.0041 | 0.280 | 0.160 |
| M0b logreg (supervised) | 0.7037 | 0.8934 | 0.9379 | 0.5033 | 0.834 | 0.630 |
| M1_nb cosine | 0.2705 | 0.4173 | 0.4686 | 0.1715 | 0.352 | 0.225 |
| M1_nb_maxcode | 0.2840 | 0.4382 | 0.4886 | 0.1696 | 0.374 | 0.233 |
| M1_stem_maxcode | 0.3327 | 0.5081 | 0.5724 | 0.2201 | 0.462 | 0.260 |
| M1_notes_maxcode | 0.2976 | 0.5716 | 0.6718 | 0.1905 | 0.381 | 0.251 |
| M1_notes_incl_maxcode | 0.3205 | 0.5735 | 0.6671 | 0.2078 | 0.431 | 0.258 |
| M2a_kw_maxcode | 0.3415 | 0.6347 | 0.7186 | 0.2241 | 0.441 | 0.285 |
| M2a_full_maxcode | 0.3708 | 0.6424 | 0.7282 | 0.2448 | 0.473 | 0.313 |
| M2c_kw (enriched text × M2a_full) | 0.3804 | 0.6412 | 0.7155 | 0.2578 | 0.483 | 0.323 |
| M3 fastText (supervised) | 0.7230 | 0.9241 | 0.9591 | 0.5392 | 0.835 | 0.660 |

## NL-2 — cost (fit time, predict speed, model size, one-time LLM)

The division-side LLM enrichment (M2a/M2c) is a one-time 623-call cost shared across those rows.

| method | fit s | predict s/1k | model on disk | LLM (one-time) |
| --- | --- | --- | --- | --- |
| M0a majority | 0.0 | 0.024 | - | - |
| M0b logreg (supervised) | 1666.8 | 0.100 | - | - |
| M1_nb cosine | 8.8 | 0.050 | - | - |
| M1_nb_maxcode | 7.6 | 0.091 | - | - |
| M1_stem_maxcode | 10.9 | 0.094 | - | - |
| M1_notes_maxcode | 11.8 | 0.075 | - | - |
| M1_notes_incl_maxcode | 11.4 | 0.101 | - | - |
| M2a_kw_maxcode | 11.2 | 0.103 | - | 623 calls / 647,652 tok |
| M2a_full_maxcode | 11.4 | 0.109 | - | 623 calls / 647,652 tok |
| M2c_kw (enriched text × M2a_full) | 11.1 | 0.114 | - | 623 calls / 647,652 tok |
| M3 fastText (supervised) | 59.4 | 0.322 | 891 MB | - |

## Text-field ablation (top-1, weighted)

| method | activity | activity+purpose | +name |
| --- | --- | --- | --- |
| M0b logreg | 0.6931 | 0.7037 | 0.7222 |
| M1_nb_maxcode | - | 0.2840 | - |
| M3 fastText | 0.7223 | 0.7230 | 0.7312 |

M3 fastText **macro-F1** by field: activity 0.5450, activity+purpose 0.5392, +name 0.5603 (purpose slightly lowers macro-F1; name raises it).

## Learning curve (weighted, 83 divisions, B=1000)

Nested stratified subsets; full-size settings, no re-tuning. M2a_full_maxcode (label-free) reference: top-1 0.3666, top-10 0.7342. Figure: `reports/figures/learning_curve.png`.

| method | n train | top-1 | top-10 | macro-F1 | seen share | seen/unseen |
| --- | --- | --- | --- | --- | --- | --- |
| M0b |  10,005 | 0.5727 [0.5700,0.5753] | 0.8558 [0.8540,0.8577] | - | - | 0.820 / 0.502 |
| M0b |  49,998 | 0.6505 [0.6478,0.6531] | 0.9074 [0.9057,0.9090] | - | - | 0.841 / 0.578 |
| M0b | 100,006 | 0.6764 [0.6738,0.6788] | 0.9229 [0.9214,0.9244] | - | - | 0.841 / 0.605 |
| M0b | 359,559 | 0.7063 [0.7037,0.7091] | 0.9392 [0.9380,0.9405] | - | - | 0.837 / 0.635 |
| M3 |  10,005 | 0.6347 [0.6322,0.6372] | 0.8998 [0.8984,0.9012] | - | - | 0.844 / 0.575 |
| M3 |  49,998 | 0.6968 [0.6944,0.6994] | 0.9433 [0.9421,0.9448] | - | - | 0.851 / 0.638 |
| M3 | 100,006 | 0.7120 [0.7096,0.7146] | 0.9515 [0.9503,0.9528] | - | - | 0.848 / 0.653 |
| M3 | 359,559 | 0.7308 [0.7284,0.7334] | 0.9605 [0.9593,0.9617] | - | - | 0.841 / 0.671 |

**Break-even:** both M3 and M0b already exceed the M2a_full reference (top-1 0.367, top-10 0.734) at the smallest tested size (10,000 labelled records), so the label-free method is overtaken with **fewer than 10,000 labels**; the exact crossing is below the tested range (4-point curve).

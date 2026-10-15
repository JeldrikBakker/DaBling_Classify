# Task 06 results — text-data enrichment and the 2×2 design

Weighted, on the same 10,000-record evaluation subsample (division 00 excluded, 83 divisions). No new fits: vocabularies/IDF and class vectors are those of the task-05 rungs; only the *document* text of the subsample changes. One of 10,000 records had invalid enrichment JSON and falls back to its raw D-B6 text.

**Enriched-best text variant = `kw`** (highest top-1 in the M2c column: 0.3804).

## 1. The 2×2 (cells = top-1 / top-10 / macro-F1, weighted)

| text \ division | raw stemmed (M1_stem) | M2a_full |
| --- | --- | --- |
| raw (D-B6) | 0.3327 / 0.5724 / 0.2201 | 0.3708 / 0.7282 / 0.2448 |
| enriched-best (kw) | 0.3383 / 0.5176 / 0.2225 | 0.3804 / 0.7155 / 0.2578 |

## 2. Text variants (M2b = enriched text × raw division; M2c = × M2a_full)

| variant | M2b (× M1_stem): top1/top10/mF1 | M2c (× M2a_full): top1/top10/mF1 |
| --- | --- | --- |
| T_kw | 0.3383/0.5176/0.2225 | 0.3804/0.7155/0.2578 |
| T_norm | 0.3035/0.5615/0.2052 | 0.2967/0.6865/0.2091 |
| T_all | 0.3460/0.5825/0.2255 | 0.3664/0.7323/0.2458 |

## 3. Seen / unseen accuracy (weighted)

| cell | acc all | acc seen | acc unseen |
| --- | --- | --- | --- |
| raw × M1_stem | 0.333 | 0.462 | 0.260 |
| raw × M2a_full | 0.371 | 0.473 | 0.313 |
| T_kw × M1_stem | 0.338 | 0.459 | 0.270 |
| T_norm × M1_stem | 0.303 | 0.411 | 0.243 |
| T_all × M1_stem | 0.346 | 0.462 | 0.281 |
| T_kw × M2a_full | 0.380 | 0.483 | 0.323 |
| T_norm × M2a_full | 0.297 | 0.340 | 0.272 |
| T_all × M2a_full | 0.366 | 0.460 | 0.314 |

## 4. Paired differences — the four edges and the diagonal (B=1000, seed 1)

`s` = share of bootstrap resamples with the same sign.

| comparison | Δ top-1 | Δ top-10 |
| --- | --- | --- |
| division effect (text raw) | +0.0381 [+0.0271,+0.0487] s=1.00 | +0.1558 [+0.1460,+0.1650] s=1.00 |
| division effect (text enriched) | +0.0421 [+0.0317,+0.0525] s=1.00 | +0.1979 [+0.1883,+0.2072] s=1.00 |
| text effect (div raw) | +0.0056 [-0.0004,+0.0122] s=0.96 | -0.0547 [-0.0614,-0.0479] s=1.00 |
| text effect (div M2a_full) | +0.0096 [+0.0023,+0.0168] s=0.99 | -0.0127 [-0.0197,-0.0057] s=1.00 |
| diagonal: M2c_best − M1_stem | +0.0477 [+0.0363,+0.0586] s=1.00 | +0.1431 [+0.1331,+0.1545] s=1.00 |

## 5. Interaction (top-1)

Text effect (div raw) +0.0056 + division effect (text raw) +0.0381 = +0.0437; observed diagonal +0.0477 → **interaction +0.0040** (the two effects roughly add, slight positive synergy).

## 6. Cost–benefit of text-side enrichment

Best enriched-text cell = **M2c_kw** (top-1 0.3804). Over the raw-text M2a_full cell it gains **+0.0096 top-1** and **-0.0127 top-10**, bought with 8,891 LLM calls on the subsample (4.4 h). Per 1,000 calls that is **+0.00108 top-1** and **-0.00143 top-10**. Projected text-side wall-clock: full valid test **44.5 h**, whole register **213 h**. Against the division side (one-time 623 calls / 55.9 min for +0.038 top-1), **text-side enrichment does not earn its cost at this text length**: a marginal top-1 gain, a top-10 loss, for ~48× the division-side cost.


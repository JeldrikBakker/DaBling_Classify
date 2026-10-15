# 01 — Data profile summary (S1)

_Generated 2026-09-04 13:49:11.287871 from `train_norwaydata_2026-01-13.parquet` and `test_norwaydata_2026-01-13.parquet`. Descriptive only._

## Row counts
- Train: **440 746** rows
- Test: **110 182** rows

## NACE target (`nace_21_code`)
- Format: `NN.NN` (regex `^[0-9]{2}\.[0-9]{2}$`), e.g. 84.22, 25.92, 28.95, 17.22, 24.41, 87.91, 99.00, 51.22
- Distinct full-depth codes: train **623**, test **591**
- Codes failing to parse: train **0**, test **0**
- Distinct 2-digit divisions: train **87**, test **84**

## 2-digit class distribution
- Share of 10 largest classes (train): **61.53%**
- Classes with < 50 train records: **7**; < 100: **10**; < 500: **28**
- Train and test share the same 2-digit class set: **FALSE**
  - only in train: 99, 12, 05

## Text fields (train)
- **company_name**: blank 0.00% (0), < 3 tokens 27.00%; token quantiles (min/25/50/75/90/99/max): 1/2/3/3/4/6/24
- **company_activity**: blank 0.00% (17), < 3 tokens 16.09%; token quantiles (min/25/50/75/90/99/max): 0/4/8/16/25/50/341
- **company_purpose**: blank 15.54% (68 478), < 3 tokens 21.78%; token quantiles (min/25/50/75/90/99/max): 0/4/14/23/36/66/763

### Language
- Dataset `language` field: Bokmål=424 589, Nynorsk=16 157
- Detector: textcat (Cavnar-Trenkle n-gram, TC_byte_profiles) on 2000 sampled activity texts:
  - danish: 72.49% (1449)
  - norwegian: 11.51% (230)
  - swedish: 6.55% (131)
  - frisian: 4.60% (92)
  - middle_frisian: 1.00% (20)
  - esperanto: 0.55% (11)
  - icelandic: 0.45% (9)
  - estonian: 0.25% (5)

## Duplicates (activity text)
- Train exact dup records: **154 142** (34.97%); distinct texts 286 587
- Test exact dup records: **32 632** (29.62%); distinct texts 77 548
- Train near-dup records (normalised): **155 351** (35.25%)
- Test near-dup records (normalised): **32 892** (29.85%)
- **Cross-split (leakage flag):** test rows whose activity text also appears in train — exact **42 957** (38.99% of test); normalised **43 279** (39.28%)

## Oddities
- Records with company name matching the word 'test': **25**; activity: **56**
- Max tokens in an activity text: **341**
- Full-depth codes with no English name: **1**
- Most frequent activity texts (train), top 5:
  - 14 644x — "Holdingselskap."
  - 6 045x — "Investering i aksjer og verdipapirer."
  - 6 043x — "Borettslag."
  - 5 375x — "Eierseksjonssameie"
  - 4 550x — "Utleie av fast eiendom."


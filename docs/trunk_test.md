# Colleague tests — protocol and scoring sheets

_Task 15 part C. Three tests with people who did not build the workbench: the **trunk test** on screens 1–2, the
**coder test** on screen 3 with two coders, and the **design test** on screen 4. The questions come from the screen
specifications (`docs/design/spec_scherm*.md`, sections "Trunk-test"); `docs/design/bouwplan_v2.md` §5 places the
tests. The results go into `docs/DECISIONS.md` (what changes because of them) and into this file's result tables._

**For every test:** the reference machine (or a laptop with the workbench restored, `docs/validation_reference_machine.md`
items 1–2), the Norwegian project loaded, the interface language the participant prefers (en / nl / de; note which),
a screen at 1920 × 1080 or the participant's own. The observer takes notes and does not help, explain or point; when a
participant is stuck for more than 60 seconds the observer notes it and moves on. No LLM call is made in any of the
three tests (token budget 0); the coding card runs in blind mode, so it shows no LLM suggestions.

---

## 1. Trunk test — screens 1 and 2 (cold, five seconds, four questions)

**Participants:** at least three colleagues who have never seen the workbench or the mockup (statisticians or
classification staff; at least one who does not code in R). One participant at a time; the others do not watch.

**Preparation:** the app open on the Data screen of `norway_nace`, data loaded and set up (status card filled), the
browser window maximised, nothing hovered. The second screen (Enrich › Classes) is prepared in a second tab in the same
state.

**Procedure per screen:**

1. Say: "I will show you a screen for five seconds. Then I will ask you four questions. There are no wrong answers;
   we test the screen, not you."
2. Show the screen for **5 seconds** (stopwatch), then hide it (switch to a blank tab).
3. Ask the four questions in order; write down the answer **verbatim**; do not show the screen again.
4. Then show the screen again without a time limit and ask: "What did you look at first? What did you expect to find
   that you did not see?" Write down the answers.

**Questions — screen 1 (Data & setup):**

| # | Question | A correct answer names … |
|---|---|---|
| 1.1 | Which project is this? | the project name in the header (norway_nace / the Norwegian register) |
| 1.2 | Is the data already connected? | yes — train and test are loaded (the file rows / the status card counts) |
| 1.3 | What is the next main action? | Next (go to Setup / lock the setup), or the health check if not yet run |
| 1.4 | Where are the red flags? | the status card (test texts seen in train, open flags) or the health-check findings |

**Questions — screen 2 (Enrich › Classes):**

| # | Question | A correct answer names … |
|---|---|---|
| 2.1 | Which layers are there for this project? | the layer table (titles, notes, LLM layers, …) |
| 2.2 | Which classes are thinly described? | the class table's hint ("enrichment" / few tokens) or the short descriptions |
| 2.3 | What will an enrichment cost before you click it? | the cost column / the estimate next to Apply layers |
| 2.4 | Where do you see what the previous enrichment did? | the layer's version, cost record and inspection (seen flag, examples) |

**Scoring:** per question **2** = correct and specific, **1** = partly correct or only the area ("somewhere top right"),
**0** = wrong or "don't know". Per screen a score of 0–8. **Acceptance:** each screen scores **≥ 6 of 8** for at least
two of three participants, and no single question scores 0 for the majority. A question that fails is a finding for the
screen (layout or wording), recorded in DECISIONS with the participants' verbatim answers.

### Scoring sheet — trunk test (one per participant)

```
Participant: P__    Date: ________    Role: ______________________    R user: yes / no    Interface language: en / nl / de
Observer: __________

Screen 1 (Data & setup) — shown 5 s at __:__
  1.1 Project?            answer: ______________________________________   score 0 / 1 / 2
  1.2 Data connected?     answer: ______________________________________   score 0 / 1 / 2
  1.3 Next main action?   answer: ______________________________________   score 0 / 1 / 2
  1.4 Red flags where?    answer: ______________________________________   score 0 / 1 / 2
                                                                   screen 1 total: ___ / 8
  Looked at first: ____________________________________________________________
  Expected but missing: _______________________________________________________

Screen 2 (Enrich › Classes) — shown 5 s at __:__
  2.1 Which layers?            answer: _________________________________   score 0 / 1 / 2
  2.2 Thin classes?            answer: _________________________________   score 0 / 1 / 2
  2.3 Cost before clicking?    answer: _________________________________   score 0 / 1 / 2
  2.4 What the last one did?   answer: _________________________________   score 0 / 1 / 2
                                                                   screen 2 total: ___ / 8
  Looked at first: ____________________________________________________________
  Expected but missing: _______________________________________________________

Other remarks: ________________________________________________________________
```

Optional, same procedure: the trunk questions of screens 3–5 from the specifications — screen 3 (coder: what to code,
how many are left, which mode, where to look up a class; manager: which batches run, the IAA, whether the round is
ready), screen 4 (which rows are ready, what they will cost, where the button is), screen 5 (which row is best, on
which split that was measured, how many records go to a person at the chosen threshold).

---

## 2. Coder test — screen 3 with two coders (a real audit batch of 50 on Norway, blind, IAA reported)

**Participants:** two coders who know NACE (SN 2025) and code Norwegian activity descriptions in their work. They code
independently, on separate machines or one after the other, and do not talk about the units.

**The batch (prepared by the analyst, not by the coders):**

1. Screen 3 › **New batch** › *Measure quality (audit)*, on the project `norway_nace`.
2. Score source (reviewer, 2026-11-24): **a dev design row — fastText on dev — not a promotion.** The test is about the
   screen, not about the model, so it uses no test-set unit and no lockbox look. **Open:** the engine does not yet offer
   a dev design run as a batch source (audit and gold batches draw from a full test-set run or a population run; only
   `train` batches draw from a cross-fitted run on train). How the frame is built is decided with the reviewer (task 16
   status report); until then this step cannot be prepared as written.
3. Size **50**, coders **two** (their coder ids), **overlap 100 %** (both coders code all 50 units, so the agreement is
   measured on all of them), no gold items. Mode: **blind** (forced for audit batches: no LLM suggestions, no model
   suggestion).
4. Write down the batch id and the seed.

**The lockbox — decided (reviewer, 2026-11-24):** the audit units come from the locked test split. This test reports
**only the agreement between the coders** (α, κ, time per unit). **No audit estimate is computed** on these units and
no round is closed: that would be a counted look at the test set for a test about the screen, not about the quality of
a model.

**Procedure:**

1. Each coder gets a two-minute introduction to the coding card by the observer, on **three practice texts from the
   fixture** (not from the batch): where the text is, how to search a class, how to enter a code, "none of these",
   comment, skip.
2. The coder codes the 50 units at their own pace; the observer notes questions and hesitations but does not answer
   questions about classes.
3. Afterwards each coder fills in the short questionnaire on the sheet.
4. The analyst runs the agreement (Screen 3 › Quality: per batch the overall agreement, Krippendorff's α, the pairwise
   κ, and the disagreements); disagreements are adjudicated by a third coder or a recorded decision (the adjudication
   form on Screen 3), never by the analyst choosing a side silently.

**What is reported (from the workbench, not by hand):**

| Figure | Source |
|---|---|
| units coded per coder, units skipped, "none of these" | the label store (`label_store.R`) |
| time per unit (median, 90th percentile) | the labels' `duration_s` |
| overall agreement, Krippendorff's α, κ (two coders), number of disagreements | Screen 3 › Quality (`batch_agreement()`) |
| disagreements resolved and how (third coder / decision) | the adjudication records |
| agreement of each coder with the run's predicted code (informative only; never a quality figure of the coders) | the batch's units and the run's predictions |

**Acceptance (for the screen, not for the coders):** both coders finish the 50 units without the observer's help after
the practice texts; no coder fails to find how to look up a class; every label has its provenance (coder, mode, time,
what was visible); the agreement figures come out of the screen without manual work. The value of α is a result, not a
pass mark: it is reported as measured, with the number of units.

### Scoring sheet — coder test (one per coder)

```
Coder id: ________    Date: ________    Batch id: ________    Seed: ____    Mode: blind
Experience with NACE coding: ___ years    Interface language: en / nl / de    Observer: __________

Practice (3 fixture texts): completed without help?  yes / no    notes: ______________________________
Start __:__   End __:__   Units coded: ___ / 50   Skipped: ___   "None of these": ___

Observer notes (hesitations, questions, errors in using the card):
  ____________________________________________________________________________________
  ____________________________________________________________________________________

Questionnaire (coder; 1 = strongly disagree … 5 = strongly agree)
  Q1  I always knew which text I had to code.                          1  2  3  4  5
  Q2  I could find a class quickly when I did not know the code.       1  2  3  4  5
  Q3  I knew how many units were left.                                 1  2  3  4  5
  Q4  It was clear what to do when no class fitted.                    1  2  3  4  5
  Q5  The card did not push me towards an answer.                      1  2  3  4  5
  What slowed you down most? ______________________________________________________________
  What would you change first? ____________________________________________________________
```

### Result sheet — coder test (one per batch, filled by the analyst from the workbench)

```
Batch id: ________   Run (score source): ________________________   Threshold of the frame: ______
Units: 50   Coders: ____ and ____   Overlap: 100 %

Coder A: coded ___ skipped ___ none ___ median s/unit ___ p90 s/unit ___
Coder B: coded ___ skipped ___ none ___ median s/unit ___ p90 s/unit ___
Overall agreement: ___ %   Krippendorff's alpha: _____   kappa (A-B): _____   on ___ units
Disagreements: ___   adjudicated: ___ (third coder ___ / decision ___)
Agreement with the run's code (informative): A ___ %  B ___ %  final label ___ %
(No audit estimate: reviewer decision of 2026-11-24.)
```

---

## 3. Design test — "write a design from the table" (screen 4)

**Participants:** two or three statisticians or methodologists who did not take part in the build; at least one who has
not seen the design grammar before.

**Preparation:** a finished design run on dev on `norway_nace` with the deliverable preset (or `aggregate_check_v1`),
its rows visible on Screen 5; the Design screen open with an empty design; the grammar help (the **?** next to the
text field) available.

**Tasks (read aloud, one at a time; time each):**

| # | Task | Correct when … |
|---|---|---|
| D1 | "Look at the table on Screen 5. Which row is the best, and on which data was that measured?" | names the best row by top-1 (or the stated objective) and says **dev** (or dev → test for a promoted row) |
| D2 | "Write a design with the two best supervised rows combined by a learned combiner." | a row such as `logreg + fastText -> stack` that parses (no error under "What will run") |
| D3 | "Add a row that sends the records fastText is unsure about (score below 0.5) to logistic regression." | a cascade such as `fastText -> logreg (< 0.5)` that parses |
| D4 | "Before running: what will these rows cost, and where do you see it?" | reads the cost box (seconds, LLM calls) next to Run |
| D5 | "Which of your rows learns something on dev, and why is that allowed?" | the combiner / threshold is fitted on dev; dev is for tuning; the test set is not used |
| D6 | "Save the design and run it." | the design is saved (versioned name) before the run starts; the run starts as the one background job |

Do **not** promote anything in this test (no test-set use).

**Scoring:** per task **2** = correct without help, **1** = correct after using the grammar help or the builder buttons
or after one wrong attempt, **0** = not achieved within 3 minutes. Total 0–12. Also record per task the time and, for
D2 and D3, the text typed at each attempt (the parse errors are design input for the error messages).
**Acceptance:** every participant reaches **≥ 8 of 12**, and D2 and D3 are achieved (score ≥ 1) by all.

### Scoring sheet — design test (one per participant)

```
Participant: P__    Date: ________    Role: ______________________    Seen the grammar before: yes / no
Interface language: en / nl / de    Observer: __________    Design run shown: ______________________

D1 best row + split       answer: ______________________________   time ___ s   score 0 / 1 / 2
D2 combiner row           typed:  ______________________________   time ___ s   score 0 / 1 / 2
                          attempts / parse errors: ___________________________________________
D3 cascade row            typed:  ______________________________   time ___ s   score 0 / 1 / 2
                          attempts / parse errors: ___________________________________________
D4 cost before running    answer: ______________________________   time ___ s   score 0 / 1 / 2
D5 what learns on dev     answer: ______________________________   time ___ s   score 0 / 1 / 2
D6 saved, then run        saved as: ____________  job started: yes / no   time ___ s   score 0 / 1 / 2
                                                                         total: ___ / 12
Used the builder buttons: yes / no    Used the grammar help: yes / no
Remarks: ______________________________________________________________________________
```

---

## Results (fill in after the tests)

| Test | Date | Participants | Scores | Acceptance met | Findings (DECISIONS entry) |
|---|---|---|---|---|---|
| Trunk test screen 1 | | | | | |
| Trunk test screen 2 | | | | | |
| Coder test (batch id) | | | α = , κ = , n = | | |
| Design test | | | | | |

# Notes for the instruction book (collected from the reviews; the book itself is written in task 15)

Each note: a lesson from the work that a user of the workbench needs, with the case it came from.

## Name the denominator: "dev records" and "dev records of valid classes" are two numbers

A report always says which one it means. On Norway the dev split has **44,080 records**; a design run evaluates the
**39,957 dev records of the valid classes** (the excluded classes, such as `00`, are left out of the evaluation). Task 14
part B first reported the aggregate case as "full dev 44,080 records" while every figure was computed on 39,957 (the two
halves, 20,320 + 19,637, add up to 39,957); corrected in part C. The same holds for test: "test records", "test records of
valid classes" and "the evaluation subsample (with weights)" are three numbers. Rule: every count in a report names its
population.

## A correction validated on its own sample validates nothing (the 0.0011 case)

A confusion-matrix correction of class totals reproduces the true shares of the sample its matrix came from. Averaging two
cross-applied halves rebuilds that situation: on Norway it gave a total variation of 0.0011 against 0.017 for each half on its
own (task 14 part B). The matrix comes from another sample than the one corrected; two directions are reported separately.

## Test-suite totals count warnings

testthat's expectation count includes captured warnings; a fixed warning makes the total drop without a test being lost
(task 14 part B: 5,026 -> 4,907). The figures that matter are failed tests and errors.

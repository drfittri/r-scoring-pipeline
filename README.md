# r-scoring-pipeline

A parameterised R pipeline that scores a prepared client cohort, runs eight automated checks against the scoring output, and writes a client-ready PowerPoint deck, an Excel workbook and a run manifest. When a check fails, the pipeline writes an escalation note to the senior analyst instead of a client deliverable.

**[Read the project page](https://drfittri.github.io/r-scoring-pipeline/)** &middot; [released-run QC report](https://drfittri.github.io/r-scoring-pipeline/qc-cohort-A.html) &middot; [held-run QC report](https://drfittri.github.io/r-scoring-pipeline/qc-cohort-B.html) &middot; [generated deck (PDF)](https://drfittri.github.io/r-scoring-pipeline/assets/deck-cohort-A.pdf)

---

## What is real in this repository and what is not

This is a portfolio project, not client work. The workflow is complete and runs end to end, so the artefacts it produces can be opened and read.

**The scenario is invented.** Northgate Communications is not a real company. The monthly engagement, the model version history in which 1.1.0 supersedes 1.0.0, the upstream team delivering the cohorts and the senior analyst addressed in the escalation note are invented on the same basis. The defect in cohort B was introduced by the author in [`data-raw/00_make_cohorts.R`](data-raw/00_make_cohorts.R).

**The data is real and so are the results.** The records are the public IBM Telco customer churn extract, an anonymised sample dataset published for teaching and benchmarking. No record is simulated. Every figure quoted in this README, on the project page and in the generated deck is computed by the code in this repository from that extract, and is reproduced by running the pipeline.

---

## The data

7,043 residential telecommunications accounts, one row per customer: an identifier, nineteen descriptive fields and a churn flag.

| Group | Fields |
|---|---|
| Account | Tenure in months, contract type (month-to-month, one year, two year), paperless billing, payment method, monthly charges, total charges |
| Services | Phone, multiple lines, internet service (DSL, fibre, none), online security, online backup, device protection, technical support, streaming television, streaming films |
| Customer | Gender, senior citizen, partner, dependents |
| Outcome | Whether the account churned within the observation window. 26.5% did |

Eleven records have a tenure of zero and a blank total-charges field. They are new accounts, and are excluded rather than imputed, leaving 7,032. [`data-raw/00_make_cohorts.R`](data-raw/00_make_cohorts.R) splits those into three files that stand in for the artefacts a scoring analyst receives: a training and reference frame of 4,219 records, and two scoring cohorts of 1,406 and 1,407 records. [`R/02_fit.R`](R/02_fit.R) holds back a quarter of the training frame, so the model is fitted on 3,164 records and the remaining 1,055 supply the reference score distribution and the validation AUC that later runs are judged against.

Realised outcomes are written to separate files. At scoring time the analyst does not hold them; they mature after the observation window closes and enable the two back-test checks.

The extract is gitignored and not committed. It is IBM's Telco customer churn sample, mirrored on Kaggle as [`blastchar/telco-customer-churn`](https://www.kaggle.com/datasets/blastchar/telco-customer-churn). Place it at `data-raw/telco.csv` to rebuild the cohorts.

## The analysis

The question is which accounts are most likely to cancel over the coming window, so that a retention team can be given a contact list of workable size.

The outcome is binary and the quantity required is a probability per account, so the estimator is a main-effects logistic regression: `stats::glm`, binomial family, logit link. The specification is declared in [`config/run_config.yml`](config/run_config.yml) and carries fourteen terms, of which contract type is the strongest. It discriminates at an AUC of 0.836 on the held-out reference set.

Each scored account receives a predicted probability and a risk tier, assigned on boundaries fixed by the reference distribution so that tier definitions do not move between runs. The top three tiers form the recommended contact list. The deck, the workbook and the checks report on that list and on whether the run that produced it is fit to hand over.

The estimator is conventional and is not the subject of the repository. The subject is the layer around it: the contract enforced on the delivery, the eight checks run against the scoring output, the gate that decides whether a run reaches the client, and the manifest written on every run.

---

## The deliverable

Eleven slides, produced by [`R/06_report_pptx.R`](R/06_report_pptx.R) from the scoring output. Every number, table and figure is injected from the run; no slide content is entered manually.

![Executive summary slide](docs/assets/slide-02.png)

![Quality control slide](docs/assets/slide-08.png)

The quality-control table is included in the client deck rather than supplied separately, so the recommendation and the checks behind it are read together.

---

## What the pipeline actually does

```
contract  ->  fit  ->  score  ->  QUALITY CONTROL  ->  gate
                                                        |
                                       gate open -------+------- gate closed
                                             |                        |
                                  deck, workbook,             escalation note,
                                    QC report, manifest        QC report, manifest
```

Quality control runs between scoring and deliverable generation. A run that fails a pre-handoff check does not reach the deck-writing step.

| Module | Responsibility |
|---|---|
| [`R/00_contract.R`](R/00_contract.R) | Checks the delivery against the input contract declared in the config: required columns, unique key, numeric ranges, permitted factor levels, missingness. A breach is reported to upstream rather than repaired in place. |
| [`R/01_prep.R`](R/01_prep.R) | Type and level harmonisation, with the row count asserted through the step. Imposes the training frame's factor coding so a cohort missing a level is still scored under the model's own coding. |
| [`R/02_fit.R`](R/02_fit.R) | Fits the current and superseded model versions, and records the reference score distribution, reference AUC and per-level training support that later runs are judged against. |
| [`R/03_score.R`](R/03_score.R) | Scores the cohort under both versions and assigns risk tiers on boundaries fixed by the reference distribution, so tier definitions are stable between runs. |
| [`R/04_qc_scores.R`](R/04_qc_scores.R) | The eight checks. |
| [`R/05_figures.R`](R/05_figures.R) | Every figure that reaches the deck. |
| [`R/06_report_pptx.R`](R/06_report_pptx.R) | The client deck. |
| [`R/07_report_xlsx.R`](R/07_report_xlsx.R) | The scored workbook, with the QC verdict included as a worksheet in the same file. |
| [`R/08_escalation.R`](R/08_escalation.R) | The note written instead of a deliverable when the gate closes. |
| [`R/09_qc_report.R`](R/09_qc_report.R) | Standalone HTML QC report, written on every run including a held one. |
| [`R/99_manifest.R`](R/99_manifest.R) | The run manifest. |

---

## The eight checks

The checks separate into two families according to whether they require realised outcomes. Calibration and discrimination do, and are therefore not computable at the moment a cohort is scored.

**Pre-handoff.** Executable at scoring time without outcomes. These gate release.

| # | Check | What it interrogates |
|---|---|---|
| 1 | Completeness | Every delivered record carries a score; no silent row loss between delivery and output |
| 2 | Score validity | Unique identifiers; scores within the unit interval |
| 3 | Distribution drift | Population stability index of the score against the reference, and of every predictor against the training frame |
| 4 | Training support | Whether any scored record lands on a factor level the model saw too few times to have learned from |
| 5 | Rank stability | Proportion of records receiving a different decision under the current model version than under the version it supersedes |
| 6 | Disclosure guard | Identifier-shaped columns in the export; cells below the small-cell threshold |

**Back-test.** Requires realised outcomes, so it runs once the observation window has closed. These report on the model, not on the delivery, and do not gate the current run.

| # | Check | What it interrogates |
|---|---|---|
| 7 | Calibration | Decile table of predicted against realised risk; Hosmer and Lemeshow test |
| 8 | Discrimination | AUC with confidence interval, against the AUC recorded at validation |

Thresholds are declared in [`config/run_config.yml`](config/run_config.yml), not embedded in the code. The population stability bands follow the operational reading conventional in scorecard work: below 0.10 stable, 0.10 to 0.25 warranting review, above 0.25 warranting investigation before release.

---

## Detection of an upstream fault

Two cohorts ship with the repository. Cohort A is clean. Cohort B carries a realistic upstream defect, introduced in [`data-raw/00_make_cohorts.R`](data-raw/00_make_cohorts.R) and documented nowhere else: a billing-system migration has relabelled a subset of month-to-month accounts as two-year contracts. Contract type is the strongest single predictor in this model, so the recode lowers predicted risk while leaving realised churn untouched.

The quality-control module has no knowledge of the fault and must detect it from the scoring output alone.

```
$ Rscript run_pipeline.R --cohort B

[3/6] quality control of the scoring output

      1. Completeness         pre-handoff  PASS   1407 of 1407 scored
      2. Score validity       pre-handoff  PASS   0 duplicate ids, 0 out of range
      3. Distribution drift   pre-handoff  FAIL   score PSI 0.136; worst feature Contract PSI 0.456
      4. Training support     pre-handoff  PASS   0 records on thin support
      5. Rank stability       pre-handoff  PASS   3.1% cross the threshold
      6. Disclosure guard     pre-handoff  PASS   0 identifier-shaped columns, 0 small cells

[5/6] release gate CLOSED, no client deliverable written
      escalation outputs/escalations/churn_propensity-B-...-escalation.txt
```

Per-feature stability locates the movement rather than only announcing it. From the [escalation note](outputs/escalations):

```
Composition of Contract, reference against cohort:

  level                     reference %     cohort %      PSI share
  Two year                        24.8%        54.4%          0.233
  Month-to-month                  54.4%        25.3%          0.223
  One year                        20.8%        20.3%          0.000
```

The note reports what the checks show and what they do not. A movement of this size is consistent with a genuine shift in the customer base, a change in how the source system records the field, or a defect in the extract. The scoring output cannot distinguish these, and the note proposes reconciliation against the source system as the next step.

### Effect of the fault on the deliverable

The repository also carries the same 1,407 customers with the contract field as it should have arrived. Nothing else differs between the two files, so the comparison is controlled. The corrected file is not available to the pipeline at scoring time and plays no part in detection; it is used only to quantify the consequence of releasing a run the gate would have stopped.

| | Delivered as corrected | Delivered with the fault |
|---|---|---|
| Mean predicted risk | 25.5% | 19.0% |
| Realised churn | 26.4% | 26.4% |
| AUC | 0.851 | 0.824 |
| Hosmer and Lemeshow p | 0.131 | < 0.001 |
| Customers on the contact list | 424 | 242 |
| Realised churners on that list | 253 of 372 (68.0%) | 151 of 372 (40.6%) |

Discrimination degrades by 0.027, so a run assessed on AUC alone would have appeared acceptable. The effect is on calibration and therefore on the contact list, which is 182 customers smaller and omits 102 who went on to churn.

---

## How a run is documented

Every run writes a manifest, whether it released or was held. Digests are recorded for the configuration and for every input and output file, so the link between a delivery and the artefacts it produced can be verified after the fact.

```json
{
  "run": {
    "id": "churn_propensity-A-20260723T131234Z",
    "timestamp_utc": "2026-07-23 13:12:34 UTC",
    "status": "released",
    "analyst": "M. F. F. Fauzi",
    "awaiting_review_by": "Senior Analyst (pending sign-off)"
  },
  "model": {
    "id": "churn_propensity",
    "version": "1.1.0",
    "supersedes": "1.0.0",
    "estimator": "stats::glm, binomial family, logit link",
    "training_records": 3164,
    "reference_records": 1055,
    "reference_auc": 0.8362,
    "reference_auc_ci": [0.8104, 0.8621]
  },
  "inputs": {
    "configuration": { "path": "config/run_config.yml", "sha256_16": "4da5af9739d4ab49" },
    "cohort": { "path": "data/cohort_A.csv", "sha256_16": "7983c2e4cb3a7d5b", "rows_delivered": 1406 }
  },
  "row_accounting": { "delivered": 1406, "scored": 1406, "missing_scores": 0, "flagged_for_contact": 454 },
  "quality_control_summary": { "pre_handoff_pass": 5, "pre_handoff_warn": 1, "pre_handoff_fail": 0, "release_gate": "open" }
}
```

Full examples are in [`outputs/manifests/`](outputs/manifests).

---

## Running it

```bash
Rscript data-raw/00_make_cohorts.R          # once, to build the cohorts
Rscript run_pipeline.R --cohort A           # clean delivery, gate opens
Rscript run_pipeline.R --cohort B           # faulted delivery, gate closes
Rscript run_pipeline.R --cohort A --backtest  # once outcomes have matured
```

The process exits 0 on a released run and 1 on a held one, so a scheduler registers a held run as a failed job.

Requires R 4.3 or later and `tidyverse`, `officer`, `flextable`, `openxlsx`, `pROC`, `yaml`, `digest`, `jsonlite`, `broom`, `scales`.

[`docs/SOP.md`](docs/SOP.md) is the written procedure an analyst follows to execute a run, quality-check it and hand it off.

---

## Scope and limitations

- The estimator is a main-effects logistic regression. The specification is conventional; the subject of the repository is the control layer around a scoring run rather than the model itself.
- The data is the public IBM Telco customer churn extract, treated as a delivery arriving from an upstream team. Cleaning is upstream's responsibility and is not performed here.
- Cohort B's fault is synthetic and its mechanism was chosen by the author. Detection demonstrates that the checks are correctly specified against a fault of this kind; it does not establish general fault detection.
- The Hosmer and Lemeshow test gains power with sample size and can reject on differences too small to matter operationally. On cohort A it rejects at p = 0.006 against a mean calibration gap of 2.2 percentage points, with discrimination maintained. The verdict is reported unchanged, with the statistic and the gap alongside it.

---

MIT licensed. Built by [Mohd Fittri Fahmi Fauzi](https://github.com/drfittri).

# Standard operating procedure: monthly scoring run

**Scope.** Execution, quality control and handoff of a scheduled churn propensity scoring run.
**Applies to.** The analyst executing the run. Sign-off authority rests with the senior analyst named in `config/run_config.yml`.
**Version.** 1.1, aligned to model version 1.1.0.

---

## 1. Before the run

1. Confirm the delivery has arrived at `data/cohort_<id>.csv` and record the date it was received.
2. Confirm no change has been made to `config/run_config.yml` since the previous run. If a change was made, record what changed and why in the engagement log. A configuration change alters the digest recorded in the manifest.
3. Do not open the delivery in Excel or edit it. Corrections are made by the upstream team and redelivered, so that the file scored is the file received.

---

## 2. Executing the run

```bash
Rscript run_pipeline.R --cohort <id>
```

Add `--backtest` only when the observation window for the cohort has closed and matured outcomes are present at `data/cohort_<id>_outcomes.csv`.

The process exits 0 on a released run and 1 on a held one. Do not suppress the exit code in a scheduler.

---

## 3. Reading the result

The console prints each check with its verdict. The same table appears in the HTML quality-control report at `outputs/qc/`, written on every run including a held one.

### 3.1 All pre-handoff checks PASS

Proceed to section 4.

### 3.2 One or more pre-handoff checks WARN

The gate remains open and the deliverables are written. Before handoff:

- Read the detail line for each flagged check in the quality-control report.
- Record in the engagement log why the flag is acceptable for this run, or escalate it if it is not.
- Confirm the flag appears on the caveats slide of the deck. It is placed there automatically; check that the wording is appropriate for a client audience.

A flag repeated on the same check across consecutive runs is escalated even when each individual run was acceptable, since drift accumulates across runs.

### 3.3 Any pre-handoff check FAILS

The gate closes. No deck or workbook is written. An escalation note is written to `outputs/escalations/`.

1. Do not rerun the pipeline expecting a different result. The run is deterministic; the same delivery produces the same verdict.
2. Do not adjust a threshold in `config/run_config.yml` to clear the gate. Thresholds are changed only by agreement with the senior analyst, in advance of a run, with the reason recorded.
3. Read the escalation note in full. It states which check failed, on what statistic, which predictor moved, and what the checks do and do not show.
4. Send the note to the senior analyst the same working day. Do not send it to the client.
5. Hold any operational list from a previous run. A previous list was built on a different delivery and is not a substitute.

### 3.4 A back-test check fails

The gate is unaffected, because the back-test family reports on the model rather than on the delivery. Raise the finding with the senior analyst within two working days, with the calibration table and the discrimination result from the quality-control report attached.

The Hosmer and Lemeshow test gains power with sample size. Report the mean calibration gap alongside the p-value.

---

## 4. Handoff

1. Attach the deck, the workbook and the quality-control report together. Do not send scores without the accompanying checks.
2. State the run identifier in the handoff message. It appears in the deck footer, on the workbook cover sheet and in the manifest.
3. The deck is released to the senior analyst, not to the client. The cover slide and the caveats slide both state that the run is pending review.
4. Do not edit the deck. An error on a slide indicates an error in the pipeline, and the correction belongs in the code so that subsequent runs are also correct. An edited deck no longer corresponds to its manifest and cannot be reproduced.

---

## 5. Retention

Retain for each run, for the period agreed in the engagement:

- the manifest at `outputs/manifests/`
- the quality-control report at `outputs/qc/`
- the deck and workbook, or the escalation note for a held run
- the delivery as received, unmodified

The manifest records digests for the configuration and for every input and output. With the retained delivery, this is sufficient to reproduce the run.

---

## 6. Changing the model or the thresholds

1. A model version change requires the previous version to remain configured under `model.previous_version`, so that the rank-stability check can quantify what the change does to live decisions.
2. Report the rank-stability result to the client before the first run on a new version. A version change that moves a material share of customers across the decision threshold affects client operations as well as the model.
3. A threshold change is agreed in advance and recorded. Thresholds are not changed after a verdict has been seen.

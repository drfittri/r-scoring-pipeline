#!/usr/bin/env Rscript
# ==============================================================================
# run_pipeline.R  SINGLE ENTRY POINT
# ==============================================================================
# Usage:
#   Rscript run_pipeline.R --cohort A
#   Rscript run_pipeline.R --cohort B
#   Rscript run_pipeline.R --cohort A --backtest       # outcomes have matured
#   Rscript run_pipeline.R --config config/run_config.yml --cohort A
#
# Order of operations, which is the point of the file:
#
#   contract  ->  fit  ->  score  ->  QUALITY CONTROL  ->  gate
#                                                            |
#                                          gate open  -------+------- gate closed
#                                                |                        |
#                                     deck, workbook, QC report    escalation note,
#                                                                    QC report
#
# The quality-control step sits between the scores and the deliverable, not
# after it. A run that fails cannot produce a client deck, because the deck is
# written on the far side of the gate.
# ==============================================================================

suppressPackageStartupMessages({
  library(tidyverse)
  library(officer)
  library(flextable)
  library(openxlsx)
  library(pROC)
  library(yaml)
  library(digest)
  library(jsonlite)
  library(scales)
  library(broom)
})

for (f in list.files("R", pattern = "\\.R$", full.names = TRUE)) source(f)

# ---- arguments --------------------------------------------------------------

args <- commandArgs(trailingOnly = TRUE)
arg <- function(flag, default = NULL) {
  i <- which(args == flag)
  if (length(i) == 0) return(default)
  if (i == length(args) || startsWith(args[i + 1], "--")) return(TRUE)
  args[i + 1]
}

config_path <- arg("--config", "config/run_config.yml")
cohort_id   <- arg("--cohort", "A")
backtest    <- isTRUE(arg("--backtest", FALSE))

cfg <- yaml::read_yaml(config_path)

rule <- function(ch = "-") cat(strrep(ch, 78), "\n")
step <- function(...) cat(sprintf(...), "\n")

rule("=")
cat("SCORING PIPELINE\n")
rule("=")
step("configuration   %s", config_path)
step("cohort          %s", cohort_id)
step("model           %s version %s", cfg$model$id, cfg$model$version)
step("back-test       %s", if (backtest) "requested" else "not requested")
rule()

# ---- run identity -----------------------------------------------------------

cohort_path  <- file.path(cfg$data$cohort_dir, sprintf("cohort_%s.csv", cohort_id))
outcome_path <- file.path(cfg$data$cohort_dir, sprintf("cohort_%s_outcomes.csv", cohort_id))

stopifnot("cohort file not found" = file.exists(cohort_path))

run_time <- Sys.time()
attr(run_time, "tzone") <- "UTC"

run <- list(
  run_id        = sprintf("%s-%s-%s", cfg$model$id, cohort_id,
                          format(run_time, "%Y%m%dT%H%M%SZ")),
  run_timestamp = format(run_time, "%Y-%m-%d %H:%M:%S UTC"),
  run_date      = format(run_time, "%d %B %Y"),
  cohort_label  = cohort_id,
  cohort_file   = basename(cohort_path),
  cohort_path   = cohort_path,
  outcome_path  = if (backtest) outcome_path else NULL,
  config_path   = config_path,
  config_sha    = file_digest(config_path),
  input_sha     = file_digest(cohort_path),
  client        = cfg$client$name,
  model_version = cfg$model$version,
  r_version     = paste(R.version$major, R.version$minor, sep = "."),
  packages      = vapply(c("tidyverse", "officer", "flextable", "openxlsx",
                           "pROC", "yaml", "digest", "jsonlite"),
                         function(p) as.character(utils::packageVersion(p)), character(1))
)

for (d in unlist(cfg$output[grepl("_dir$", names(cfg$output))])) {
  dir.create(d, showWarnings = FALSE, recursive = TRUE)
}

# ---- 1. fit -----------------------------------------------------------------

step("[1/6] fitting %s version %s and superseded version %s",
     cfg$model$id, cfg$model$version, cfg$model$previous_version)
fitted <- fit_models(cfg$data$train_reference, cfg)
step("      training n = %s, reference holdout n = %s, reference AUC %.3f (95%% CI %.3f to %.3f)",
     comma(fitted$n_fit), comma(fitted$n_reference), fitted$reference_auc,
     fitted$reference_auc_ci[1], fitted$reference_auc_ci[2])

# ---- 2. contract and scoring ------------------------------------------------

step("[2/6] checking the delivery against the input contract and scoring")
scored <- score_cohort(cohort_path, fitted, cfg)
n_clause <- nrow(scored$contract$findings)
n_clause_fail <- sum(scored$contract$findings$status == "FAIL")
step("      contract: %d of %d clauses passed", n_clause - n_clause_fail, n_clause)
if (!scored$contract$passed) {
  cat("\n")
  print(dplyr::filter(scored$contract$findings, status == "FAIL"))
  stop("delivery breaches the input contract; run halted before scoring is used")
}
step("      scored %s records, mean predicted risk %.3f",
     comma(nrow(scored$scores)), mean(scored$scores$score))

# ---- 3. quality control -----------------------------------------------------

step("[3/6] quality control of the scoring output")
outcomes <- NULL
if (backtest) {
  stopifnot("outcome file not found" = file.exists(outcome_path))
  outcomes <- readr::read_csv(outcome_path, show_col_types = FALSE)
  step("      back-test enabled on %s matured outcomes", comma(nrow(outcomes)))
}
qc <- run_qc(scored, fitted, cfg, outcomes = outcomes)

cat("\n")
for (i in seq_len(nrow(qc$verdict))) {
  v <- qc$verdict[i, ]
  cat(sprintf("      %d. %-20s %-12s %-5s  %s\n",
              v$n, v$check, v$family, v$status, v$statistic))
}
cat("\n")

# ---- run-level narrative values, all derived, none typed --------------------

feat  <- qc$detail$feature_psi
worst <- feat[1, ]
psi_score <- as.numeric(stringr::str_match(
  qc$verdict$statistic[qc$verdict$check == "Distribution drift"], "score PSI ([0-9.]+)")[, 2])

run$psi_score     <- psi_score
run$worst_feature <- worst$variable
run$worst_psi     <- worst$psi
run$psi_reading   <- dplyr::case_when(
  psi_score >= cfg$qc$psi_fail ~ "Above the investigation threshold",
  psi_score >= cfg$qc$psi_warn ~ "Above the review threshold",
  TRUE ~ "Within the stable band"
)
run$gate_colour <- if (qc$release) "#2f7a52" else "#a32222"
run$gate_line <- if (qc$release) {
  sprintf("Release gate open. %d pre-handoff checks cleared%s. Scoring output released for senior review.",
          sum(qc$verdict$family == "pre-handoff"),
          if (qc$n_warn > 0) sprintf(", %d carrying a review flag", qc$n_warn) else "")
} else {
  sprintf("Release gate closed. %d pre-handoff check(s) failed.", qc$n_fail)
}
if (!is.null(qc$detail$auc)) {
  a <- qc$detail$auc
  run$performance_line <- sprintf(
    "AUC on matured outcomes is %.3f (95%% CI %.3f to %.3f) against a reference of %.3f, a change of %+.3f. Mean predicted risk %.3f against a realised rate of %.3f.",
    a$auc, a$ci[1], a$ci[2], a$reference, -a$drop,
    mean(qc$detail$calibration$expected * qc$detail$calibration$n) /
      mean(qc$detail$calibration$n),
    sum(qc$detail$calibration$observed * qc$detail$calibration$n) /
      sum(qc$detail$calibration$n))
}

s <- scored$scores
run$recommendations <- c(
  sprintf("Contact the %s customers in tiers %d to %d. They hold %s of the cohort's total predicted risk while accounting for %s of its volume.",
          comma(sum(s$flagged)),
          cfg$scoring$risk_tiers - cfg$scoring$action_tiers + 1, cfg$scoring$risk_tiers,
          percent(sum(s$score[s$flagged]) / sum(s$score), accuracy = 0.1),
          percent(mean(s$flagged), accuracy = 0.1)),
  "Treat the tier, not the individual probability, as the unit of action. Tier boundaries are fixed on the reference distribution and are stable between runs; a single customer's probability is not.",
  sprintf("Retain the run identifier %s against any campaign built on this list, so that outcome can later be attributed to the model version that produced it.",
          run$run_id),
  "Rerun on the next delivery rather than reusing this list. Predicted risk is conditional on the inputs as they stood at extraction."
)
run$caveats <- c(
  "The model ranks; it does not establish that a listed customer will churn, and it carries no causal claim about the predictors shown.",
  sprintf("The cohort's input distribution has moved from the training frame by a score PSI of %.3f, with the largest movement in %s. %s.",
          psi_score, worst$variable, run$psi_reading),
  if (is.null(qc$detail$calibration)) {
    "Outcomes for this cohort have not matured, so calibration and discrimination are carried forward from validation rather than measured on this cohort."
  } else {
    sprintf("Calibration and discrimination reported here are measured on matured outcomes for this cohort (Hosmer and Lemeshow p = %.4f).",
            qc$detail$hosmer_lemeshow$p_value)
  },
  "This deck has not yet been reviewed. It is released to the senior analyst, not to the client."
)

# ---- 4. the gate ------------------------------------------------------------

outputs <- list(deck = NULL, workbook = NULL, qc_report = NULL,
                escalation = NULL, manifest = NULL)

step("[4/6] generating figures")
figs <- list(
  rule    = file.path(cfg$output$figure_dir, "rule.png"),
  dist    = file.path(cfg$output$figure_dir, sprintf("%s_distribution.png", run$run_id)),
  tiers   = file.path(cfg$output$figure_dir, sprintf("%s_tiers.png", run$run_id)),
  drivers = file.path(cfg$output$figure_dir, sprintf("%s_drivers.png", run$run_id)),
  psi     = file.path(cfg$output$figure_dir, sprintf("%s_psi.png", run$run_id))
)

# accent rule, drawn once and reused on every slide
if (!file.exists(figs$rule)) {
  png(figs$rule, width = 2400, height = 12, res = 200)
  par(mar = rep(0, 4))
  plot.new(); plot.window(c(0, 1), c(0, 1))
  rect(0, 0, 0.62, 1, col = "#0e5f7a", border = NA)
  rect(0.62, 0, 1, 1, col = "#b45309", border = NA)
  dev.off()
}

invisible(fig_score_distribution(scored, fitted, cfg, figs$dist))
invisible(fig_risk_tiers(scored, cfg, figs$tiers))
invisible(fig_drivers(fitted, figs$drivers))
invisible(fig_feature_psi(qc, cfg, figs$psi))
if (!is.null(qc$detail$calibration)) {
  figs$calibration <- file.path(cfg$output$figure_dir, sprintf("%s_calibration.png", run$run_id))
  figs$roc         <- file.path(cfg$output$figure_dir, sprintf("%s_roc.png", run$run_id))
  invisible(fig_calibration(qc, figs$calibration))
  invisible(fig_roc(qc, figs$roc))
}

rule()
if (qc$release) {

  step("[5/6] release gate OPEN, writing client deliverables")
  outputs$deck <- build_deck(
    scored, fitted, qc, cfg, run, figs,
    file.path(cfg$output$deck_dir, sprintf("%s_deck.pptx", run$run_id)))
  step("      deck       %s", outputs$deck)

  outputs$workbook <- build_workbook(
    scored, qc, cfg, run,
    file.path(cfg$output$workbook_dir, sprintf("%s_scores.xlsx", run$run_id)))
  step("      workbook   %s", outputs$workbook)

} else {

  step("[5/6] release gate CLOSED, no client deliverable written")
  outputs$escalation <- write_escalation(
    scored, qc, cfg, run,
    file.path(cfg$output$escalation_dir, sprintf("%s_escalation.txt", run$run_id)))
  step("      escalation %s", outputs$escalation)
  cat("\n")
  cat(paste(readLines(outputs$escalation)[1:14], collapse = "\n"), "\n      ...\n\n")
}

outputs$qc_report <- qc_report_html(
  scored, fitted, qc, cfg, run, outputs,
  file.path(cfg$output$qc_dir, sprintf("%s_qc.html", run$run_id)))
step("      QC report  %s", outputs$qc_report)

# ---- 6. manifest ------------------------------------------------------------

step("[6/6] writing the run manifest")
outputs$manifest <- write_manifest(
  scored, fitted, qc, cfg, run, outputs,
  file.path(cfg$output$manifest_dir, sprintf("%s_manifest.json", run$run_id)))
step("      manifest   %s", outputs$manifest)

rule("=")
cat(sprintf("%s  |  cohort %s  |  %s\n", run$run_id, cohort_id,
            if (qc$release) "RELEASED FOR REVIEW" else "HELD AND ESCALATED"))
rule("=")

quit(status = if (qc$release) 0L else 1L)

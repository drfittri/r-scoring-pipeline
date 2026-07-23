# ==============================================================================
# 99_manifest.R  RUN MANIFEST
# ==============================================================================
# One record per run, written whether the run released or was held. The
# manifest is the answer to the question a reviewer or an auditor asks six
# months later: what was run, on what data, under which parameters, with what
# result, and can it be reproduced.
#
# Digests are recorded for the configuration and for every input and output
# file, so that a later claim about which file produced which deck is
# verifiable rather than remembered.
# ==============================================================================

file_digest <- function(path) {
  if (is.null(path) || !file.exists(path)) return(NA_character_)
  substr(digest::digest(file = path, algo = "sha256"), 1, 16)
}

write_manifest <- function(scored, fitted, qc, cfg, run, outputs, out_path) {

  m <- list(
    run = list(
      id = run$run_id,
      timestamp_utc = run$run_timestamp,
      status = if (qc$release) "released" else "held",
      analyst = cfg$client$analyst,
      awaiting_review_by = cfg$client$reviewer
    ),
    client = list(
      name = cfg$client$name,
      engagement = cfg$client$engagement
    ),
    model = list(
      id = cfg$model$id,
      version = cfg$model$version,
      supersedes = cfg$model$previous_version,
      estimator = "stats::glm, binomial family, logit link",
      formula = trimws(cfg$model$formula),
      previous_formula = trimws(cfg$model$previous_formula),
      training_records = fitted$n_fit,
      reference_records = fitted$n_reference,
      reference_auc = round(fitted$reference_auc, 4),
      reference_auc_ci = round(fitted$reference_auc_ci, 4),
      reference_event_rate = round(fitted$reference_rate, 4)
    ),
    inputs = list(
      configuration = list(path = run$config_path, sha256_16 = run$config_sha),
      training_frame = list(path = cfg$data$train_reference,
                            sha256_16 = file_digest(cfg$data$train_reference),
                            rows = fitted$n_fit + fitted$n_reference),
      cohort = list(path = run$cohort_path, sha256_16 = run$input_sha,
                    label = run$cohort_label, rows_delivered = scored$n_in),
      outcomes = if (is.null(run$outcome_path)) NULL else
        list(path = run$outcome_path, sha256_16 = file_digest(run$outcome_path))
    ),
    parameters = list(
      decision_threshold = cfg$scoring$decision_threshold,
      risk_tiers = cfg$scoring$risk_tiers,
      action_tiers = cfg$scoring$action_tiers,
      psi_warn = cfg$qc$psi_warn,
      psi_fail = cfg$qc$psi_fail,
      auc_drop_warn = cfg$qc$auc_drop_warn,
      auc_drop_fail = cfg$qc$auc_drop_fail,
      sparse_support_min_n = cfg$qc$sparse_support_min_n,
      small_cell_threshold = cfg$qc$small_cell_threshold,
      seed = 20260723
    ),
    row_accounting = list(
      delivered = scored$n_in,
      scored = nrow(scored$scores),
      missing_scores = sum(is.na(scored$scores$score)),
      flagged_for_contact = sum(scored$scores$flagged)
    ),
    input_contract = purrr::pmap(scored$contract$findings, function(...) {
      r <- list(...); list(clause = r$check, status = r$status, detail = r$detail)
    }),
    quality_control = purrr::pmap(qc$verdict, function(...) {
      r <- list(...)
      list(n = r$n, check = r$check, family = r$family, status = r$status,
           statistic = r$statistic, criterion = r$threshold, detail = r$detail)
    }),
    quality_control_summary = list(
      pre_handoff_pass = sum(qc$verdict$family == "pre-handoff" & qc$verdict$status == "PASS"),
      pre_handoff_warn = qc$n_warn,
      pre_handoff_fail = qc$n_fail,
      release_gate = if (qc$release) "open" else "closed"
    ),
    outputs = purrr::imap(outputs, function(p, nm) {
      if (is.null(p)) return(NULL)
      list(artefact = nm, path = p, sha256_16 = file_digest(p))
    }),
    environment = list(
      r_version = run$r_version,
      platform = R.version$platform,
      packages = run$packages
    )
  )

  jsonlite::write_json(m, out_path, auto_unbox = TRUE, pretty = TRUE, null = "null")
  out_path
}

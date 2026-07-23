# ==============================================================================
# 07_report_xlsx.R  SCORED WORKBOOK
# ==============================================================================
# The operational deliverable. The deck carries the argument; the workbook
# carries the list the retention team works from, with the quality-control
# verdict travelling in the same file so that the scores are never read apart
# from the checks that cleared them.
# ==============================================================================

build_workbook <- function(scored, qc, cfg, run, out_path) {

  id <- cfg$data$id_column
  wb <- openxlsx::createWorkbook()

  hdr <- openxlsx::createStyle(textDecoration = "bold", fontColour = "#ffffff",
                               fgFill = "#0e5f7a", halign = "left", border = "bottom")
  pct <- openxlsx::createStyle(numFmt = "0.0%")

  # ---- 1. cover -------------------------------------------------------------
  openxlsx::addWorksheet(wb, "Run")
  cover <- tibble::tribble(
    ~Item, ~Value,
    "Client",                cfg$client$name,
    "Engagement",            cfg$client$engagement,
    "Cohort",                run$cohort_label,
    "Run identifier",        run$run_id,
    "Run timestamp (UTC)",   run$run_timestamp,
    "Model",                 sprintf("%s version %s", cfg$model$id, cfg$model$version),
    "Records scored",        format(nrow(scored$scores)),
    "Flagged for contact",   format(sum(scored$scores$flagged)),
    "Pre-handoff checks",    sprintf("%d passed, %d flagged for review, %d failed",
                                     sum(qc$verdict$family == "pre-handoff" & qc$verdict$status == "PASS"),
                                     qc$n_warn, qc$n_fail),
    "Release status",        if (qc$release) "Released for senior review" else "Held, escalated",
    "Prepared by",           cfg$client$analyst,
    "Awaiting sign-off from", cfg$client$reviewer,
    "Input file digest",     run$input_sha,
    "Configuration digest",  run$config_sha
  )
  openxlsx::writeData(wb, "Run", cover, headerStyle = hdr)
  openxlsx::setColWidths(wb, "Run", 1:2, c(26, 74))

  # ---- 2. scoring output ----------------------------------------------------
  openxlsx::addWorksheet(wb, "Scores")
  out <- scored$scores %>%
    dplyr::arrange(dplyr::desc(score)) %>%
    dplyr::transmute(
      !!id := .data[[id]],
      predicted_risk = round(score, 4),
      risk_tier,
      flagged_for_contact = ifelse(flagged, "Yes", "No"),
      decision_at_threshold = ifelse(decision, "Contact", "Monitor"),
      predicted_risk_previous_version = round(score_previous, 4),
      decision_changed = ifelse((score >= cfg$scoring$decision_threshold) !=
                                  (score_previous >= cfg$scoring$decision_threshold),
                                "Yes", "No")
    )
  openxlsx::writeData(wb, "Scores", out, headerStyle = hdr)
  openxlsx::addStyle(wb, "Scores", pct, rows = 2:(nrow(out) + 1), cols = 2, gridExpand = TRUE)
  openxlsx::addStyle(wb, "Scores", pct, rows = 2:(nrow(out) + 1), cols = 6, gridExpand = TRUE)
  openxlsx::freezePane(wb, "Scores", firstRow = TRUE)
  openxlsx::setColWidths(wb, "Scores", 1:7, c(16, 15, 11, 20, 22, 31, 18))

  # ---- 3. quality control ---------------------------------------------------
  openxlsx::addWorksheet(wb, "Quality control")
  openxlsx::writeData(wb, "Quality control",
                      qc$verdict %>%
                        dplyr::select(`#` = n, Check = check, Family = family,
                                      Status = status, Statistic = statistic,
                                      Criterion = threshold, Detail = detail),
                      headerStyle = hdr)
  openxlsx::setColWidths(wb, "Quality control", 1:7, c(4, 20, 13, 9, 42, 42, 80))
  openxlsx::freezePane(wb, "Quality control", firstRow = TRUE)

  # ---- 4. input movement ----------------------------------------------------
  openxlsx::addWorksheet(wb, "Input movement")
  openxlsx::writeData(wb, "Input movement",
                      qc$detail$feature_psi %>%
                        dplyr::transmute(Predictor = variable,
                                         `Population stability index` = round(psi, 4),
                                         Status = status),
                      headerStyle = hdr)
  openxlsx::setColWidths(wb, "Input movement", 1:3, c(24, 28, 10))

  if (!is.null(qc$detail$worst_feature_levels)) {
    openxlsx::addWorksheet(wb, "Largest movement")
    openxlsx::writeData(wb, "Largest movement",
                        qc$detail$worst_feature_levels %>%
                          dplyr::transmute(Level = level,
                                           `Reference %` = round(reference_pct, 2),
                                           `Cohort %` = round(cohort_pct, 2),
                                           `PSI contribution` = round(contribution, 4)),
                        headerStyle = hdr)
    openxlsx::setColWidths(wb, "Largest movement", 1:4, c(24, 14, 14, 18))
  }

  # ---- 5. input contract ----------------------------------------------------
  openxlsx::addWorksheet(wb, "Input contract")
  openxlsx::writeData(wb, "Input contract",
                      scored$contract$findings %>%
                        dplyr::select(Dataset = dataset, Clause = check,
                                      Status = status, Detail = detail),
                      headerStyle = hdr)
  openxlsx::setColWidths(wb, "Input contract", 1:4, c(18, 26, 10, 70))

  # ---- 6. back-test, when outcomes have matured -----------------------------
  if (!is.null(qc$detail$calibration)) {
    openxlsx::addWorksheet(wb, "Back-test")
    openxlsx::writeData(wb, "Back-test",
                        qc$detail$calibration %>%
                          dplyr::transmute(Decile = decile, Customers = n,
                                           `Mean predicted risk` = round(expected, 4),
                                           `Realised churn rate` = round(observed, 4),
                                           Gap = round(expected - observed, 4)),
                        headerStyle = hdr)
    openxlsx::setColWidths(wb, "Back-test", 1:5, c(9, 12, 22, 22, 10))
  }

  openxlsx::saveWorkbook(wb, out_path, overwrite = TRUE)
  out_path
}

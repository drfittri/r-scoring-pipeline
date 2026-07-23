# ==============================================================================
# 06_report_pptx.R  CLIENT DECK
# ==============================================================================
# Assembles the client deliverable from the scoring output and the
# quality-control result. Every number, table and figure on every slide is
# injected from the run. Nothing on any slide is typed by a person, so the deck
# cannot state something the run did not produce.
#
# The deck is written only when the pre-handoff quality-control family clears.
# The caller enforces that; this module is not reached on a halted run.
# ==============================================================================

# The bullet glyph is resolved once, at load, against the locale actually in
# force. Rscript starts in the C locale on some hosts, which would write the
# glyph as mojibake into the deck, so the ASCII form is used when a UTF-8
# locale is not available.
BULLET <- local({
  ok <- suppressWarnings(Sys.setlocale("LC_CTYPE", "en_US.UTF-8"))
  if (identical(ok, "") || is.na(ok)) "-" else "▪"
})

TXT <- function(sz, bold = FALSE, col = "#1c2126", italic = FALSE) {
  officer::fp_text(font.size = sz, bold = bold, color = col, italic = italic,
                   font.family = "Helvetica")
}

#' Title block used on every slide after the cover
slide_header <- function(x, title, subtitle = NULL, rule_png) {
  x <- officer::ph_with(
    x, officer::fpar(officer::ftext(title, TXT(26, TRUE, "#0e5f7a"))),
    location = officer::ph_location(left = 0.62, top = 0.40, width = 12.1, height = 0.5)
  )
  x <- officer::ph_with(
    x, officer::external_img(rule_png, width = 12.1, height = 0.035),
    location = officer::ph_location(left = 0.62, top = 0.95, width = 12.1, height = 0.035)
  )
  if (!is.null(subtitle)) {
    x <- officer::ph_with(
      x, officer::fpar(officer::ftext(subtitle, TXT(12.5, FALSE, "#5a636b"))),
      location = officer::ph_location(left = 0.62, top = 1.06, width = 12.1, height = 0.42)
    )
  }
  x
}

#' Footer carrying the run identity, so a printed slide remains traceable
slide_footer <- function(x, run) {
  officer::ph_with(
    x,
    officer::fpar(officer::ftext(
      sprintf("%s  |  model %s  |  run %s  |  %s",
              run$client, run$model_version, run$run_id, run$cohort_label),
      TXT(8.5, FALSE, "#9aa3aa"))),
    location = officer::ph_location(left = 0.62, top = 7.02, width = 12.1, height = 0.28)
  )
}

bullets <- function(items, size = 13.5, spacing = 6) {
  do.call(officer::block_list, lapply(items, function(t) {
    officer::fpar(
      officer::ftext(paste0(BULLET, "  "), TXT(size, TRUE, "#b45309")),
      officer::ftext(t, TXT(size)),
      fp_p = officer::fp_par(padding.bottom = spacing, line_spacing = 1.15)
    )
  }))
}

#' Quality-control verdict rendered as a flextable with status colouring
qc_flextable <- function(verdict, width = 12.1) {
  ft <- verdict %>%
    dplyr::transmute(
      `#` = n,
      Check = check,
      Family = family,
      Status = status,
      `Statistic observed` = statistic,
      `Release criterion` = threshold
    ) %>%
    flextable::flextable() %>%
    flextable::theme_booktabs() %>%
    flextable::fontsize(size = 10.5, part = "all") %>%
    flextable::font(fontname = "Helvetica", part = "all") %>%
    flextable::bold(part = "header") %>%
    flextable::color(color = "#0e5f7a", part = "header") %>%
    flextable::bg(i = ~ Status == "PASS", j = "Status", bg = "#dff0e6") %>%
    flextable::bg(i = ~ Status == "WARN", j = "Status", bg = "#fbe8cf") %>%
    flextable::bg(i = ~ Status == "FAIL", j = "Status", bg = "#f7d6d6") %>%
    flextable::color(i = ~ Status == "PASS", j = "Status", color = "#2f7a52") %>%
    flextable::color(i = ~ Status == "WARN", j = "Status", color = "#b45309") %>%
    flextable::color(i = ~ Status == "FAIL", j = "Status", color = "#a32222") %>%
    flextable::bold(j = "Status") %>%
    flextable::align(j = c("#", "Status", "Family"), align = "center", part = "all") %>%
    flextable::padding(padding.top = 3.5, padding.bottom = 3.5, part = "all") %>%
    flextable::width(j = c("#", "Check", "Family", "Status",
                           "Statistic observed", "Release criterion"),
                     width = c(0.4, 2.0, 1.35, 0.95, 4.1, 3.3))
  ft
}

#' Build the client deck
#'
#' @return path to the written file
build_deck <- function(scored, fitted, qc, cfg, run, figs, out_path) {

  s <- scored$scores
  n <- nrow(s)
  n_flag <- sum(s$flagged)
  mean_risk <- mean(s$score)
  top_tier <- s %>% dplyr::filter(risk_tier == max(risk_tier))
  tier_cut <- cfg$scoring$risk_tiers - cfg$scoring$action_tiers

  x <- officer::read_pptx(cfg$output$deck_template)

  # ---- 1. cover -------------------------------------------------------------
  x <- officer::add_slide(x, "Blank", "Office Theme")
  x <- officer::ph_with(x, officer::external_img(figs$rule, width = 12.1, height = 0.055),
                        location = officer::ph_location(left = 0.62, top = 2.92,
                                                        width = 12.1, height = 0.055))
  x <- officer::ph_with(
    x, officer::fpar(officer::ftext(run$client, TXT(15, FALSE, "#5a636b"))),
    location = officer::ph_location(left = 0.62, top = 1.75, width = 12.1, height = 0.4))
  x <- officer::ph_with(
    x, officer::fpar(officer::ftext("Churn propensity scoring", TXT(40, TRUE, "#0e5f7a"))),
    location = officer::ph_location(left = 0.62, top = 2.10, width = 12.1, height = 0.8))
  x <- officer::ph_with(
    x,
    officer::block_list(
      officer::fpar(officer::ftext(sprintf("Cohort %s   |   %s customers scored",
                                           run$cohort_label, scales::comma(n)), TXT(15))),
      officer::fpar(officer::ftext(sprintf("Model %s   |   run %s   |   %s",
                                           run$model_version, run$run_id, run$run_date),
                                   TXT(12, FALSE, "#5a636b"))),
      officer::fpar(officer::ftext(sprintf("Prepared by %s   |   pending review by %s",
                                           cfg$client$analyst, cfg$client$reviewer),
                                   TXT(12, FALSE, "#5a636b")))
    ),
    location = officer::ph_location(left = 0.62, top = 3.15, width = 12.1, height = 1.4))
  x <- officer::ph_with(
    x,
    officer::fpar(officer::ftext(
      "Generated by the scoring pipeline. Every figure in this deck is produced from the run named above.",
      TXT(10, TRUE, "#b45309"))),
    location = officer::ph_location(left = 0.62, top = 6.6, width = 12.1, height = 0.3))

  # ---- 2. executive summary -------------------------------------------------
  x <- officer::add_slide(x, "Blank", "Office Theme")
  x <- slide_header(x, "What this run found",
                    "Three points, before any detail", figs$rule)
  x <- officer::ph_with(
    x,
    bullets(c(
      sprintf("%s customers were scored. Mean predicted churn risk for the cohort is %s, against %s in the population the model was validated on.",
              scales::comma(n), scales::percent(mean_risk, accuracy = 0.1),
              scales::percent(fitted$reference_rate, accuracy = 0.1)),
      sprintf("%s customers sit in the top %d risk tiers and are the recommended contact list. They carry a mean predicted risk of %s, against %s in the remaining tiers.",
              scales::comma(n_flag), cfg$scoring$action_tiers,
              scales::percent(mean(s$score[s$flagged]), accuracy = 0.1),
              scales::percent(mean(s$score[!s$flagged]), accuracy = 0.1)),
      sprintf("All %d pre-handoff quality checks cleared%s. The scoring output is released for senior review.",
              sum(qc$verdict$family == "pre-handoff"),
              if (qc$n_warn > 0) sprintf(", with %d carrying a review flag", qc$n_warn) else "")
    ), size = 15, spacing = 12),
    location = officer::ph_location(left = 0.62, top = 1.75, width = 12.1, height = 3.4))
  x <- officer::ph_with(
    x,
    officer::fpar(officer::ftext(
      "Predicted risk is a ranking instrument. It orders customers by likelihood of churn under the conditions the model was trained on; it does not establish that any listed customer will churn.",
      TXT(11, FALSE, "#5a636b", italic = TRUE))),
    location = officer::ph_location(left = 0.62, top = 5.5, width = 12.1, height = 0.7))
  x <- slide_footer(x, run)

  # ---- 3. scored population -------------------------------------------------
  x <- officer::add_slide(x, "Blank", "Office Theme")
  x <- slide_header(x, "The scored population",
                    "Composition of the delivery as received", figs$rule)

  comp <- scored$delivery %>%
    dplyr::count(Contract) %>%
    dplyr::left_join(
      s %>% dplyr::bind_cols(Contract = scored$delivery$Contract) %>%
        dplyr::group_by(Contract) %>%
        dplyr::summarise(mean_risk = mean(score), flagged = sum(flagged), .groups = "drop"),
      by = "Contract"
    ) %>%
    dplyr::transmute(
      `Contract type` = as.character(Contract),
      Customers = scales::comma(n),
      `Share of cohort` = scales::percent(n / sum(n), accuracy = 0.1),
      `Mean predicted risk` = scales::percent(mean_risk, accuracy = 0.1),
      `Flagged for contact` = scales::comma(flagged)
    )

  ft <- flextable::flextable(comp) %>%
    flextable::theme_booktabs() %>%
    flextable::fontsize(size = 12, part = "all") %>%
    flextable::font(fontname = "Helvetica", part = "all") %>%
    flextable::bold(part = "header") %>%
    flextable::color(color = "#0e5f7a", part = "header") %>%
    flextable::align(j = 2:5, align = "right", part = "all") %>%
    flextable::padding(padding.top = 5, padding.bottom = 5, part = "all") %>%
    flextable::width(width = c(2.6, 1.7, 1.9, 2.4, 2.1))
  x <- officer::ph_with(x, ft, location = officer::ph_location(left = 0.62, top = 1.85))

  x <- officer::ph_with(
    x,
    bullets(c(
      sprintf("Delivery of %s records passed the input data contract on all %d clauses.",
              scales::comma(scored$n_in), nrow(scored$contract$findings)),
      sprintf("Tenure ranges from %d to %d months, with a median of %d.",
              min(scored$delivery$tenure), max(scored$delivery$tenure),
              stats::median(scored$delivery$tenure)),
      sprintf("Monthly charges range from %s to %s.",
              scales::dollar(min(scored$delivery$MonthlyCharges)),
              scales::dollar(max(scored$delivery$MonthlyCharges)))
    ), size = 12.5, spacing = 5),
    location = officer::ph_location(left = 0.62, top = 4.55, width = 12.1, height = 1.9))
  x <- slide_footer(x, run)

  # ---- 4. score distribution ------------------------------------------------
  x <- officer::add_slide(x, "Blank", "Office Theme")
  x <- slide_header(x, "Where the cohort sits against the reference",
                    "A cohort that has moved away from the reference is a cohort the model was not validated on",
                    figs$rule)
  x <- officer::ph_with(x, officer::external_img(figs$dist, width = 9.6, height = 4.9),
                        location = officer::ph_location(left = 0.62, top = 1.7,
                                                        width = 9.6, height = 4.9))
  x <- officer::ph_with(
    x,
    officer::block_list(
      officer::fpar(officer::ftext("Score distribution", TXT(12, TRUE, "#0e5f7a"))),
      officer::fpar(officer::ftext(sprintf("PSI %.3f", run$psi_score), TXT(30, TRUE, "#1c2126"))),
      officer::fpar(officer::ftext(run$psi_reading, TXT(11.5, FALSE, "#5a636b")),
                    fp_p = officer::fp_par(padding.bottom = 14)),
      officer::fpar(officer::ftext("Largest feature movement", TXT(12, TRUE, "#0e5f7a"))),
      officer::fpar(officer::ftext(run$worst_feature, TXT(15, TRUE, "#1c2126"))),
      officer::fpar(officer::ftext(sprintf("PSI %.3f", run$worst_psi), TXT(11.5, FALSE, "#5a636b")))
    ),
    location = officer::ph_location(left = 10.5, top = 2.1, width = 2.3, height = 4.0))
  x <- slide_footer(x, run)

  # ---- 5. risk tiers --------------------------------------------------------
  x <- officer::add_slide(x, "Blank", "Office Theme")
  x <- slide_header(x, "Risk tiers and the recommended contact list",
                    sprintf("Tiers %d to %d are flagged for retention contact",
                            tier_cut + 1, cfg$scoring$risk_tiers), figs$rule)
  x <- officer::ph_with(x, officer::external_img(figs$tiers, width = 8.3, height = 4.3),
                        location = officer::ph_location(left = 0.62, top = 1.75,
                                                        width = 8.3, height = 4.3))

  tier_tab <- s %>%
    dplyr::group_by(risk_tier) %>%
    dplyr::summarise(n = dplyr::n(), risk = mean(score), .groups = "drop") %>%
    dplyr::arrange(dplyr::desc(risk_tier)) %>%
    dplyr::slice_head(n = 5) %>%
    dplyr::transmute(Tier = risk_tier,
                     Customers = scales::comma(n),
                     `Mean risk` = scales::percent(risk, accuracy = 0.1))
  ft2 <- flextable::flextable(tier_tab) %>%
    flextable::theme_booktabs() %>%
    flextable::fontsize(size = 11, part = "all") %>%
    flextable::font(fontname = "Helvetica", part = "all") %>%
    flextable::bold(part = "header") %>%
    flextable::color(color = "#0e5f7a", part = "header") %>%
    flextable::bg(i = which(tier_tab$Tier > tier_cut), bg = "#fdf3e6") %>%
    flextable::align(j = 2:3, align = "right", part = "all") %>%
    flextable::width(width = c(0.75, 1.35, 1.3))
  x <- officer::ph_with(x, ft2, location = officer::ph_location(left = 9.35, top = 2.0))
  x <- officer::ph_with(
    x,
    officer::fpar(officer::ftext(
      sprintf("Contacting the flagged %s customers reaches %s of the cohort and covers customers carrying %s of total predicted churn risk.",
              scales::comma(n_flag), scales::percent(n_flag / n, accuracy = 0.1),
              scales::percent(sum(s$score[s$flagged]) / sum(s$score), accuracy = 0.1)),
      TXT(11.5, FALSE, "#1c2126"))),
    location = officer::ph_location(left = 9.35, top = 4.6, width = 3.4, height = 1.8))
  x <- slide_footer(x, run)

  # ---- 6. drivers -----------------------------------------------------------
  x <- officer::add_slide(x, "Blank", "Office Theme")
  x <- slide_header(x, "What moves the score",
                    "Adjusted associations from the fitted model. These describe the model, not a causal mechanism.",
                    figs$rule)
  x <- officer::ph_with(x, officer::external_img(figs$drivers, width = 11.4, height = 5.0),
                        location = officer::ph_location(left = 0.62, top = 1.7,
                                                        width = 11.4, height = 5.0))
  x <- slide_footer(x, run)

  # ---- 7. model performance -------------------------------------------------
  x <- officer::add_slide(x, "Blank", "Office Theme")
  if (!is.null(figs$calibration)) {
    x <- slide_header(x, "Model performance on matured outcomes",
                      sprintf("Back-test on the preceding cohort, for which the observation window has closed"),
                      figs$rule)
    x <- officer::ph_with(x, officer::external_img(figs$roc, width = 5.9, height = 4.25),
                          location = officer::ph_location(left = 0.62, top = 1.85,
                                                          width = 5.9, height = 4.25))
    x <- officer::ph_with(x, officer::external_img(figs$calibration, width = 5.9, height = 4.25),
                          location = officer::ph_location(left = 6.85, top = 1.85,
                                                          width = 5.9, height = 4.25))
    x <- officer::ph_with(
      x,
      officer::fpar(officer::ftext(run$performance_line, TXT(12, FALSE, "#1c2126"))),
      location = officer::ph_location(left = 0.62, top = 6.25, width = 12.1, height = 0.6))
  } else {
    x <- slide_header(x, "Model performance",
                      "Outcomes for this cohort have not matured. Performance is carried forward from validation.",
                      figs$rule)
    x <- officer::ph_with(
      x,
      bullets(c(
        sprintf("At validation the model reached an AUC of %.3f (95%% CI %.3f to %.3f) on a held-out sample of %s records.",
                fitted$reference_auc, fitted$reference_auc_ci[1], fitted$reference_auc_ci[2],
                scales::comma(fitted$n_reference)),
        "Calibration and discrimination for the present cohort become computable once the observation window closes, and are reported in the following month's run.",
        "Until then the pre-handoff checks, which do not require outcomes, are the basis for release."
      ), size = 14, spacing = 10),
      location = officer::ph_location(left = 0.62, top = 1.9, width = 12.1, height = 3.2))
  }
  x <- slide_footer(x, run)

  # ---- 8. quality control ---------------------------------------------------
  x <- officer::add_slide(x, "Blank", "Office Theme")
  x <- slide_header(x, "Quality control of the scoring output",
                    "Checks run against the scores themselves before this deck was written",
                    figs$rule)
  x <- officer::ph_with(x, qc_flextable(qc$verdict),
                        location = officer::ph_location(left = 0.62, top = 1.72))
  x <- officer::ph_with(
    x,
    officer::fpar(officer::ftext(run$gate_line, TXT(12, TRUE, run$gate_colour))),
    location = officer::ph_location(left = 0.62, top = 6.15, width = 12.1, height = 0.7))
  x <- slide_footer(x, run)

  # ---- 9. input movement ----------------------------------------------------
  x <- officer::add_slide(x, "Blank", "Office Theme")
  x <- slide_header(x, "Movement in the inputs since training",
                    "Reported for every predictor, whether or not it triggered a flag", figs$rule)
  x <- officer::ph_with(x, officer::external_img(figs$psi, width = 11.4, height = 4.7),
                        location = officer::ph_location(left = 0.62, top = 1.75,
                                                        width = 11.4, height = 4.7))
  x <- slide_footer(x, run)

  # ---- 10. recommendations --------------------------------------------------
  x <- officer::add_slide(x, "Blank", "Office Theme")
  x <- slide_header(x, "Recommendations and caveats", NULL, figs$rule)
  x <- officer::ph_with(
    x, officer::fpar(officer::ftext("Recommended", TXT(15, TRUE, "#0e5f7a"))),
    location = officer::ph_location(left = 0.62, top = 1.35, width = 5.8, height = 0.4))
  x <- officer::ph_with(x, bullets(run$recommendations, size = 12.5, spacing = 8),
                        location = officer::ph_location(left = 0.62, top = 1.8,
                                                        width = 5.8, height = 4.6))
  x <- officer::ph_with(
    x, officer::fpar(officer::ftext("Caveats on this run", TXT(15, TRUE, "#b45309"))),
    location = officer::ph_location(left = 6.95, top = 1.35, width = 5.8, height = 0.4))
  x <- officer::ph_with(x, bullets(run$caveats, size = 12.5, spacing = 8),
                        location = officer::ph_location(left = 6.95, top = 1.8,
                                                        width = 5.8, height = 4.6))
  x <- slide_footer(x, run)

  # ---- 11. appendix ---------------------------------------------------------
  x <- officer::add_slide(x, "Blank", "Office Theme")
  x <- slide_header(x, "Appendix: run parameters and lineage",
                    "Reproduced from the run manifest", figs$rule)
  app <- tibble::tribble(
    ~Item, ~Value,
    "Run identifier",        run$run_id,
    "Run timestamp (UTC)",   run$run_timestamp,
    "Model identifier",      sprintf("%s version %s", cfg$model$id, cfg$model$version),
    "Superseded version",    cfg$model$previous_version,
    "Estimator",             "Binomial logistic regression, main effects",
    "Training records",      scales::comma(fitted$n_fit),
    "Reference holdout",     scales::comma(fitted$n_reference),
    "Cohort delivered",      sprintf("%s (%s records)", run$cohort_file, scales::comma(scored$n_in)),
    "Input file digest",     run$input_sha,
    "Configuration digest",  run$config_sha,
    "Decision threshold",    sprintf("%.2f", cfg$scoring$decision_threshold),
    "R version",             run$r_version
  )
  ft3 <- flextable::flextable(app) %>%
    flextable::theme_booktabs() %>%
    flextable::fontsize(size = 10.5, part = "all") %>%
    flextable::font(fontname = "Helvetica", part = "all") %>%
    flextable::bold(part = "header") %>%
    flextable::color(color = "#0e5f7a", part = "header") %>%
    flextable::padding(padding.top = 2.5, padding.bottom = 2.5, part = "all") %>%
    flextable::width(width = c(3.0, 8.6))
  x <- officer::ph_with(x, ft3, location = officer::ph_location(left = 0.62, top = 1.7))
  x <- slide_footer(x, run)

  print(x, target = out_path)
  out_path
}

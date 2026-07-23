# ==============================================================================
# 05_figures.R  FIGURES
# ==============================================================================
# Every figure that reaches the client deck is produced here from the scoring
# output. No chart is drawn by hand and none is edited after generation, so the
# deck cannot drift away from the run that produced it.
# ==============================================================================

pal <- list(
  ink    = "#1c2126",
  teal   = "#0e5f7a",
  teal_l = "#7fb3c4",
  amber  = "#b45309",
  grey   = "#8b949b",
  grid   = "#e2e8ec",
  pass   = "#2f7a52",
  warn   = "#b45309",
  fail   = "#a32222"
)

theme_run <- function(base_size = 11) {
  ggplot2::theme_minimal(base_size = base_size, base_family = "Helvetica") +
    ggplot2::theme(
      plot.title      = ggplot2::element_text(face = "bold", size = base_size + 1,
                                              colour = pal$ink, margin = ggplot2::margin(b = 2)),
      plot.subtitle   = ggplot2::element_text(size = base_size - 1.5, colour = pal$grey,
                                              margin = ggplot2::margin(b = 8)),
      panel.grid.minor = ggplot2::element_blank(),
      panel.grid.major = ggplot2::element_line(colour = pal$grid, linewidth = 0.35),
      axis.title      = ggplot2::element_text(size = base_size - 1.5, colour = pal$grey),
      axis.text       = ggplot2::element_text(size = base_size - 1.5, colour = pal$ink),
      legend.position = "top",
      legend.title    = ggplot2::element_blank(),
      legend.text     = ggplot2::element_text(size = base_size - 1.5),
      plot.caption    = ggplot2::element_text(size = base_size - 3, colour = pal$grey, hjust = 0)
    )
}

save_fig <- function(p, path, w = 9, h = 4.6, dpi = 200) {
  ggplot2::ggsave(path, p, width = w, height = h, dpi = dpi, bg = "white")
  path
}

# ---- 1. score distribution against the reference ---------------------------

fig_score_distribution <- function(scored, fitted, cfg, path) {
  df <- dplyr::bind_rows(
    tibble::tibble(score = fitted$reference_scores, set = "Reference (training holdout)"),
    tibble::tibble(score = scored$scores$score,     set = "This cohort")
  )
  p <- ggplot2::ggplot(df, ggplot2::aes(score, fill = set, colour = set)) +
    ggplot2::geom_density(alpha = 0.28, linewidth = 0.6) +
    ggplot2::scale_fill_manual(values = c(pal$grey, pal$teal)) +
    ggplot2::scale_colour_manual(values = c(pal$grey, pal$teal)) +
    ggplot2::scale_x_continuous(labels = scales::percent_format(accuracy = 1)) +
    ggplot2::labs(
      title = "Predicted churn risk, cohort against reference",
      subtitle = "The reference is the training holdout the model was validated on",
      x = "Predicted probability of churn", y = "Density"
    ) +
    theme_run()
  save_fig(p, path)
}

# ---- 2. risk tiers ----------------------------------------------------------

fig_risk_tiers <- function(scored, cfg, path) {
  n_tiers <- cfg$scoring$risk_tiers
  cutoff <- n_tiers - cfg$scoring$action_tiers
  df <- scored$scores %>%
    dplyr::group_by(risk_tier) %>%
    dplyr::summarise(n = dplyr::n(), mean_risk = mean(score), .groups = "drop") %>%
    dplyr::mutate(band = ifelse(risk_tier > cutoff, "Flagged for contact", "Monitor only"))
  p <- ggplot2::ggplot(df, ggplot2::aes(factor(risk_tier), n, fill = band)) +
    ggplot2::geom_col(width = 0.75) +
    ggplot2::geom_text(ggplot2::aes(label = scales::percent(mean_risk, accuracy = 1)),
                       vjust = -0.5, size = 3, colour = pal$ink) +
    ggplot2::scale_fill_manual(values = c("Flagged for contact" = pal$amber,
                                          "Monitor only" = pal$teal_l)) +
    ggplot2::scale_y_continuous(expand = ggplot2::expansion(mult = c(0, 0.16))) +
    ggplot2::labs(
      title = "Scored population by risk tier",
      subtitle = "Tier boundaries are fixed on the reference distribution, so tiers carry the same meaning month to month. Labels give mean predicted risk.",
      x = "Risk tier (10 = highest predicted risk)", y = "Customers"
    ) +
    theme_run()
  save_fig(p, path)
}

# ---- 3. model drivers -------------------------------------------------------

fig_drivers <- function(fitted, path, top_n = 10) {
  df <- broom::tidy(fitted$model, conf.int = TRUE, exponentiate = TRUE) %>%
    dplyr::filter(term != "(Intercept)", !is.na(conf.low), is.finite(conf.high)) %>%
    dplyr::mutate(effect = abs(log(estimate))) %>%
    dplyr::slice_max(effect, n = top_n) %>%
    dplyr::mutate(
      label = term %>%
        stringr::str_replace("^Contract", "Contract: ") %>%
        stringr::str_replace("^InternetService", "Internet: ") %>%
        stringr::str_replace("^PaymentMethod", "Payment: ") %>%
        stringr::str_replace("^OnlineSecurity", "Online security: ") %>%
        stringr::str_replace("^TechSupport", "Tech support: ") %>%
        stringr::str_replace("^PaperlessBilling", "Paperless billing: ") %>%
        stringr::str_replace("^MultipleLines", "Multiple lines: ") %>%
        stringr::str_replace("^StreamingTV", "Streaming TV: ") %>%
        stringr::str_replace("^DeviceProtection", "Device protection: ") %>%
        stringr::str_replace("^SeniorCitizen", "Senior citizen: ") %>%
        stringr::str_replace("^Dependents", "Dependents: "),
      direction = ifelse(estimate > 1, "Raises churn risk", "Lowers churn risk")
    )
  p <- ggplot2::ggplot(df, ggplot2::aes(estimate, stats::reorder(label, estimate),
                                        colour = direction)) +
    ggplot2::geom_vline(xintercept = 1, colour = pal$grey, linetype = "22") +
    ggplot2::geom_errorbar(ggplot2::aes(xmin = conf.low, xmax = conf.high),
                           orientation = "y", width = 0, linewidth = 0.6) +
    ggplot2::geom_point(size = 2.4) +
    ggplot2::scale_colour_manual(values = c("Raises churn risk" = pal$amber,
                                            "Lowers churn risk" = pal$teal)) +
    ggplot2::scale_x_log10() +
    ggplot2::labs(
      title = "What moves the score",
      subtitle = "Adjusted odds ratios with 95% confidence intervals. Values right of 1 raise predicted churn risk.",
      x = "Odds ratio (log scale)", y = NULL
    ) +
    theme_run()
  save_fig(p, path, h = 5.0)
}

# ---- 4. feature movement ----------------------------------------------------

fig_feature_psi <- function(qc, cfg, path) {
  df <- qc$detail$feature_psi %>%
    dplyr::slice_max(psi, n = cfg$qc$feature_psi_top_n) %>%
    dplyr::mutate(status = factor(status, levels = c("PASS", "WARN", "FAIL")))
  p <- ggplot2::ggplot(df, ggplot2::aes(psi, stats::reorder(variable, psi), fill = status)) +
    ggplot2::geom_col(width = 0.7) +
    ggplot2::geom_vline(xintercept = cfg$qc$psi_warn, linetype = "22", colour = pal$warn) +
    ggplot2::geom_vline(xintercept = cfg$qc$psi_fail, linetype = "22", colour = pal$fail) +
    ggplot2::scale_fill_manual(values = c(PASS = pal$teal_l, WARN = pal$warn, FAIL = pal$fail),
                               drop = FALSE) +
    ggplot2::labs(
      title = "Movement in the input distribution since training",
      subtitle = sprintf("Population stability index by predictor. Dashed lines mark the review threshold at %.2f and the investigation threshold at %.2f.",
                         cfg$qc$psi_warn, cfg$qc$psi_fail),
      x = "Population stability index", y = NULL
    ) +
    theme_run()
  save_fig(p, path)
}

# ---- 5. calibration (back-test) --------------------------------------------

fig_calibration <- function(qc, path) {
  cal <- qc$detail$calibration
  if (is.null(cal)) return(NULL)
  p <- ggplot2::ggplot(cal, ggplot2::aes(expected, observed)) +
    ggplot2::geom_abline(slope = 1, intercept = 0, colour = pal$grey, linetype = "22") +
    ggplot2::geom_line(colour = pal$teal, linewidth = 0.7) +
    ggplot2::geom_point(colour = pal$teal, size = 2.4) +
    ggplot2::scale_x_continuous(labels = scales::percent_format(accuracy = 1),
                                limits = c(0, NA)) +
    ggplot2::scale_y_continuous(labels = scales::percent_format(accuracy = 1),
                                limits = c(0, NA)) +
    ggplot2::labs(
      title = "Calibration by decile of predicted risk",
      subtitle = "Points on the dashed line indicate predicted risk matching realised churn",
      x = "Mean predicted risk", y = "Realised churn rate"
    ) +
    theme_run()
  save_fig(p, path, w = 6.4, h = 4.6)
}

# ---- 6. discrimination (back-test) -----------------------------------------

fig_roc <- function(qc, path) {
  if (is.null(qc$detail$roc)) return(NULL)
  r <- qc$detail$roc
  df <- tibble::tibble(fpr = 1 - r$specificities, tpr = r$sensitivities)
  a <- qc$detail$auc
  p <- ggplot2::ggplot(df, ggplot2::aes(fpr, tpr)) +
    ggplot2::geom_abline(slope = 1, intercept = 0, colour = pal$grey, linetype = "22") +
    ggplot2::geom_line(colour = pal$teal, linewidth = 0.8) +
    ggplot2::annotate("text", x = 0.62, y = 0.18,
                      label = sprintf("AUC %.3f\n95%% CI %.3f to %.3f", a$auc, a$ci[1], a$ci[2]),
                      size = 3.4, colour = pal$ink, hjust = 0) +
    ggplot2::scale_x_continuous(labels = scales::percent_format(accuracy = 1)) +
    ggplot2::scale_y_continuous(labels = scales::percent_format(accuracy = 1)) +
    ggplot2::labs(
      title = "Discrimination on realised outcomes",
      subtitle = sprintf("Reference AUC at validation was %.3f", a$reference),
      x = "False positive rate", y = "True positive rate"
    ) +
    theme_run()
  save_fig(p, path, w = 6.4, h = 4.6)
}

# ==============================================================================
# 04_qc_scores.R  QUALITY CONTROL OF THE SCORING OUTPUT
# ==============================================================================
# The module this repository exists for.
#
# A scoring run produces numbers whether or not those numbers are fit to send.
# The checks below interrogate the scoring output itself and return an explicit
# PASS, WARN or FAIL with the statistic behind the verdict, so that the
# decision to release or to escalate is recorded rather than assumed.
#
# The checks fall into two families:
#
#   pre-handoff   executable at scoring time, when the outcome is not yet known.
#                 These gate release of the client deliverable.
#   back-test     require realised outcomes and therefore run only once the
#                 observation window has matured. They are reported for the
#                 preceding cohort, and they gate the model, not the delivery.
#
# Separating the families matters. Calibration and discrimination are the
# checks an analyst reaches for first, and neither is computable at the moment
# a cohort is scored. A control framework that assumes otherwise cannot be run
# in production.
# ==============================================================================

# ---- helpers ----------------------------------------------------------------

#' Population stability index between a reference and a comparison vector
#'
#' Numeric inputs are binned on reference quantiles; categorical inputs use
#' their levels. Empty bins are floored at a small constant so that the
#' logarithm remains defined, which is the conventional treatment.
psi <- function(reference, comparison, bins = 10) {

  eps <- 1e-6

  if (is.numeric(reference)) {
    cuts <- unique(stats::quantile(reference, probs = seq(0, 1, length.out = bins + 1),
                                   na.rm = TRUE))
    if (length(cuts) < 3) return(NA_real_)
    cuts[1] <- -Inf
    cuts[length(cuts)] <- Inf
    r <- table(cut(reference,  breaks = cuts, include.lowest = TRUE))
    c <- table(cut(comparison, breaks = cuts, include.lowest = TRUE))
  } else {
    lv <- union(levels(factor(reference)), levels(factor(comparison)))
    r <- table(factor(as.character(reference),  levels = lv))
    c <- table(factor(as.character(comparison), levels = lv))
  }

  pr <- pmax(as.numeric(r) / sum(r), eps)
  pc <- pmax(as.numeric(c) / sum(c), eps)
  sum((pc - pr) * log(pc / pr))
}

#' Per-bin contributions to a categorical population stability index
psi_detail <- function(reference, comparison) {
  eps <- 1e-6
  lv <- union(levels(factor(reference)), levels(factor(comparison)))
  r <- table(factor(as.character(reference),  levels = lv))
  c <- table(factor(as.character(comparison), levels = lv))
  pr <- pmax(as.numeric(r) / sum(r), eps)
  pc <- pmax(as.numeric(c) / sum(c), eps)
  tibble::tibble(
    level = lv,
    reference_pct = 100 * pr,
    cohort_pct = 100 * pc,
    contribution = (pc - pr) * log(pc / pr)
  ) %>% dplyr::arrange(dplyr::desc(abs(contribution)))
}

#' Hosmer and Lemeshow goodness-of-fit test on grouped predicted risk
hosmer_lemeshow <- function(observed, predicted, g = 10) {
  grp <- cut(predicted,
             breaks = unique(stats::quantile(predicted, probs = seq(0, 1, length.out = g + 1),
                                             na.rm = TRUE)),
             include.lowest = TRUE)
  tab <- tibble::tibble(observed = observed, predicted = predicted, grp = grp) %>%
    dplyr::group_by(grp) %>%
    dplyr::summarise(n = dplyr::n(),
                     obs = sum(observed),
                     exp = sum(predicted),
                     .groups = "drop") %>%
    dplyr::filter(exp > 0, exp < n)
  stat <- sum((tab$obs - tab$exp)^2 / (tab$exp * (1 - tab$exp / tab$n)))
  df <- nrow(tab) - 2
  list(statistic = stat, df = df, p_value = stats::pchisq(stat, df, lower.tail = FALSE))
}

# ---- the check suite --------------------------------------------------------

#' Run the quality-control suite against a scoring output
#'
#' @param scored output of `score_cohort()`
#' @param fitted output of `fit_models()`
#' @param cfg parsed run configuration
#' @param outcomes optional data frame of realised outcomes, enabling the
#'   back-test family
#' @return a list holding the verdict table, supporting detail, and the gate
run_qc <- function(scored, fitted, cfg, outcomes = NULL) {

  q  <- cfg$qc
  id <- cfg$data$id_column
  s  <- scored$scores
  d  <- scored$delivery
  rows <- list()
  detail <- list()

  add <- function(id_num, name, family, status, statistic, threshold, detail_text) {
    rows[[length(rows) + 1]] <<- tibble::tibble(
      n = id_num, check = name, family = family, status = status,
      statistic = statistic, threshold = threshold, detail = detail_text
    )
  }

  # ---- 1. completeness ------------------------------------------------------
  n_missing <- sum(is.na(s$score))
  n_unscored <- scored$n_in - sum(!is.na(s$score))
  add(1, "Completeness", "pre-handoff",
      if (n_missing == 0 && nrow(s) == scored$n_in) "PASS" else "FAIL",
      sprintf("%d of %d scored", sum(!is.na(s$score)), scored$n_in),
      "every delivered record carries a score",
      sprintf("%d delivered, %d scored, %d unscored, %d missing scores",
              scored$n_in, nrow(s), n_unscored, n_missing))

  # ---- 2. validity ----------------------------------------------------------
  n_dup <- sum(duplicated(s[[id]]))
  n_oob <- sum(s$score < 0 | s$score > 1, na.rm = TRUE)
  add(2, "Score validity", "pre-handoff",
      if (n_dup == 0 && n_oob == 0) "PASS" else "FAIL",
      sprintf("%d duplicate ids, %d out of range", n_dup, n_oob),
      "unique identifiers; scores within [0, 1]",
      sprintf("score range %.4f to %.4f", min(s$score), max(s$score)))

  # ---- 3. distribution drift ------------------------------------------------
  psi_score <- psi(fitted$reference_scores, s$score, bins = q$psi_bins)
  status_3 <- if (psi_score >= q$psi_fail) "FAIL" else if (psi_score >= q$psi_warn) "WARN" else "PASS"

  model_vars <- all.vars(stats::as.formula(cfg$model$formula))[-1]
  feat <- purrr::map_dfr(intersect(model_vars, names(d)), function(v) {
    tibble::tibble(variable = v,
                   psi = psi(fitted$fit_set[[v]], d[[v]], bins = q$psi_bins))
  }) %>%
    dplyr::arrange(dplyr::desc(psi)) %>%
    dplyr::mutate(
      status = dplyr::case_when(psi >= q$psi_fail ~ "FAIL",
                                psi >= q$psi_warn ~ "WARN",
                                TRUE ~ "PASS")
    )
  detail$feature_psi <- feat
  worst <- feat[1, ]
  if (worst$status == "FAIL") status_3 <- "FAIL"
  else if (worst$status == "WARN" && status_3 == "PASS") status_3 <- "WARN"

  if (!is.factor(fitted$fit_set[[worst$variable]])) {
    detail$worst_feature_levels <- NULL
  } else {
    detail$worst_feature_levels <- psi_detail(fitted$fit_set[[worst$variable]],
                                              d[[worst$variable]])
  }

  add(3, "Distribution drift", "pre-handoff", status_3,
      sprintf("score PSI %.3f; worst feature %s PSI %.3f",
              psi_score, worst$variable, worst$psi),
      sprintf("PSI below %.2f", q$psi_warn),
      sprintf("score distribution PSI %.3f against the reference; largest feature movement is %s at %.3f",
              psi_score, worst$variable, worst$psi))

  # ---- 4. sparse training support ------------------------------------------
  sup <- fitted$training_support
  sparse <- purrr::map_dfr(unique(sup$variable), function(v) {
    if (!v %in% names(d)) return(NULL)
    obs <- as.data.frame(table(as.character(d[[v]])), stringsAsFactors = FALSE)
    names(obs) <- c("level", "n_cohort")
    dplyr::left_join(dplyr::filter(sup, variable == v), obs, by = "level") %>%
      dplyr::mutate(n_cohort = tidyr::replace_na(n_cohort, 0L))
  }) %>%
    dplyr::filter(n_cohort > 0, n_train < q$sparse_support_min_n)
  detail$sparse_support <- sparse
  n_thin <- if (nrow(sparse) == 0) 0L else sum(sparse$n_cohort)
  add(4, "Training support", "pre-handoff",
      if (nrow(sparse) == 0) "PASS" else "WARN",
      sprintf("%d records on thin support", n_thin),
      sprintf("at least %d training records behind every scored level", q$sparse_support_min_n),
      if (nrow(sparse) == 0) {
        "every level present in the cohort carries adequate training support"
      } else {
        paste("thinly supported levels:",
              paste(sprintf("%s = %s (n_train = %d)", sparse$variable, sparse$level,
                            sparse$n_train), collapse = "; "))
      })

  # ---- 5. rank stability against the superseded model ----------------------
  thr <- cfg$scoring$decision_threshold
  crossing <- mean((s$score >= thr) != (s$score_previous >= thr))
  status_5 <- if (crossing >= q$rank_stability_fail) "FAIL" else if (crossing >= q$rank_stability_warn) "WARN" else "PASS"
  add(5, "Rank stability", "pre-handoff", status_5,
      sprintf("%.1f%% cross the threshold", 100 * crossing),
      sprintf("below %.0f%%", 100 * q$rank_stability_warn),
      sprintf("%.1f%% of records receive a different decision under version %s than under version %s at a threshold of %.2f",
              100 * crossing, cfg$model$version, cfg$model$previous_version, thr))

  # ---- 6. disclosure guard --------------------------------------------------
  pat <- paste(unlist(q$identifier_patterns), collapse = "|")
  export_cols <- setdiff(names(s), id)
  leaks <- grep(pat, export_cols, value = TRUE, ignore.case = TRUE)
  tier_counts <- s %>% dplyr::count(risk_tier)
  small_cells <- sum(tier_counts$n < q$small_cell_threshold)
  add(6, "Disclosure guard", "pre-handoff",
      if (length(leaks) == 0 && small_cells == 0) "PASS" else "WARN",
      sprintf("%d identifier-shaped columns, %d small cells", length(leaks), small_cells),
      sprintf("no identifier-shaped export column; no reported cell below %d", q$small_cell_threshold),
      sprintf("the scoring export carries the client key and %d derived columns; smallest risk tier holds %d records",
              length(export_cols), min(tier_counts$n)))

  # ---- back-test family -----------------------------------------------------
  if (!is.null(outcomes)) {

    j <- dplyr::inner_join(s, outcomes, by = id)
    y <- j[[cfg$model$outcome]]

    # ---- 7. calibration -----------------------------------------------------
    hl <- hosmer_lemeshow(y, j$score, g = q$calibration_deciles)
    cal <- j %>%
      dplyr::mutate(decile = dplyr::ntile(score, q$calibration_deciles)) %>%
      dplyr::group_by(decile) %>%
      dplyr::summarise(n = dplyr::n(),
                       expected = mean(score),
                       observed = mean(.data[[cfg$model$outcome]]),
                       .groups = "drop")
    detail$calibration <- cal
    detail$hosmer_lemeshow <- hl
    overall_gap <- mean(j$score) - mean(y)
    add(7, "Calibration", "back-test",
        if (hl$p_value >= q$hosmer_lemeshow_alpha) "PASS" else "FAIL",
        sprintf("Hosmer-Lemeshow p = %.4f", hl$p_value),
        sprintf("p at or above %.2f", q$hosmer_lemeshow_alpha),
        sprintf("mean predicted risk %.3f against realised rate %.3f, a gap of %+.3f",
                mean(j$score), mean(y), overall_gap))

    # ---- 8. discrimination --------------------------------------------------
    r <- pROC::roc(y, j$score, quiet = TRUE)
    auc_now <- as.numeric(pROC::auc(r))
    ci_now  <- as.numeric(pROC::ci.auc(r))[c(1, 3)]
    drop <- fitted$reference_auc - auc_now
    status_8 <- if (drop >= q$auc_drop_fail) "FAIL" else if (drop >= q$auc_drop_warn) "WARN" else "PASS"
    detail$roc <- r
    detail$auc <- list(auc = auc_now, ci = ci_now, reference = fitted$reference_auc, drop = drop)
    add(8, "Discrimination", "back-test", status_8,
        sprintf("AUC %.3f (95%% CI %.3f to %.3f)", auc_now, ci_now[1], ci_now[2]),
        sprintf("within %.02f of the reference AUC %.3f", q$auc_drop_warn, fitted$reference_auc),
        sprintf("AUC %.3f against a reference of %.3f, a change of %+.3f",
                auc_now, fitted$reference_auc, -drop))
  }

  verdict <- dplyr::bind_rows(rows)

  # The gate considers only the pre-handoff family. A back-test failure is a
  # finding about the model and is escalated, but it does not by itself stop a
  # delivery that the pre-handoff checks have cleared.
  gate <- verdict %>% dplyr::filter(family == "pre-handoff")

  list(
    verdict = verdict,
    detail  = detail,
    n_fail  = sum(gate$status == "FAIL"),
    n_warn  = sum(gate$status == "WARN"),
    release = !any(gate$status == "FAIL")
  )
}

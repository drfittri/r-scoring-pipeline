# ==============================================================================
# 03_score.R  SCORING
# ==============================================================================
# Applies the fitted model to a delivered cohort under both the current and the
# superseded model version, and assigns risk tiers. The row count of the
# delivery is asserted through to the scoring output, so that a record cannot
# be lost between delivery and deliverable without the run stopping.
# ==============================================================================

#' Score a delivered cohort
#'
#' @param cohort_path path to the delivered cohort, which carries no outcome
#' @param fitted output of `fit_models()`
#' @param cfg parsed run configuration
#' @return a list holding the delivery, the scoring output, and the contract result
score_cohort <- function(cohort_path, fitted, cfg) {

  id <- cfg$data$id_column
  raw <- readr::read_csv(cohort_path, show_col_types = FALSE)
  n_in <- nrow(raw)

  contract <- check_contract(raw, cfg, basename(cohort_path))

  cohort <- prep_frame(raw, cfg, ref = fitted$fit_set)

  p_now  <- stats::predict(fitted$model,          newdata = cohort, type = "response")
  p_prev <- stats::predict(fitted$model_previous, newdata = cohort, type = "response")

  n_tiers <- cfg$scoring$risk_tiers
  breaks <- stats::quantile(fitted$reference_scores,
                            probs = seq(0, 1, length.out = n_tiers + 1),
                            na.rm = TRUE)
  breaks[1] <- -Inf
  breaks[length(breaks)] <- Inf

  scores <- tibble::tibble(
    !!id := cohort[[id]],
    score          = as.numeric(p_now),
    score_previous = as.numeric(p_prev)
  ) %>%
    dplyr::mutate(
      # Tier boundaries come from the reference distribution, not from this
      # cohort. Tiering within the cohort would rescale the meaning of a tier
      # every month and make month-on-month comparison invalid.
      risk_tier = as.integer(cut(score, breaks = unique(breaks),
                                 labels = FALSE, include.lowest = TRUE)),
      flagged   = risk_tier > (n_tiers - cfg$scoring$action_tiers),
      decision  = score >= cfg$scoring$decision_threshold
    )

  stopifnot(
    "scored row count does not match the delivery" = nrow(scores) == n_in,
    "scoring produced missing values"              = !any(is.na(scores$score)),
    "scores fall outside the unit interval"        = all(scores$score >= 0 & scores$score <= 1)
  )

  list(
    delivery = cohort,
    scores   = scores,
    contract = contract,
    n_in     = n_in
  )
}

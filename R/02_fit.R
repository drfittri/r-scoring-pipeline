# ==============================================================================
# 02_fit.R  MODEL FITTING AND REFERENCE ESTABLISHMENT
# ==============================================================================
# Fits the current model version and the version it supersedes, and records the
# artefacts that later runs are judged against: the reference score
# distribution, the reference AUC, and the training support behind every factor
# level the model can encounter.
#
# The model itself is a main-effects logistic regression. The specification is
# deliberately conventional. The purpose of this repository is the control
# layer that surrounds a scoring run, not the estimator inside it.
# ==============================================================================

#' Fit current and previous model versions and store reference artefacts
#'
#' @param train_path path to the training frame, which must carry the outcome
#' @param cfg parsed run configuration
#' @return a list of fitted models and reference artefacts
fit_models <- function(train_path, cfg) {

  set.seed(20260723)

  train_raw <- readr::read_csv(train_path, show_col_types = FALSE)
  outcome <- cfg$model$outcome

  stopifnot(
    "training frame does not carry the outcome column" = outcome %in% names(train_raw)
  )

  contract <- check_contract(train_raw, cfg, "train_reference")
  if (!contract$passed) {
    stop("training frame breaches the input contract; fitting halted")
  }

  train_all <- prep_frame(train_raw, cfg)
  train_all[[outcome]] <- as.integer(train_all[[outcome]])

  # Internal split. The holdout is never used for fitting; it supplies the
  # reference AUC and the reference score distribution that every subsequent
  # scoring cohort is compared against.
  i <- sample(seq_len(nrow(train_all)))
  cut <- floor(0.75 * nrow(train_all))
  fit_set <- train_all[i[seq_len(cut)], ]
  ref_set <- train_all[i[(cut + 1):length(i)], ]

  f_now  <- stats::as.formula(cfg$model$formula)
  f_prev <- stats::as.formula(cfg$model$previous_formula)

  m_now  <- stats::glm(f_now,  data = fit_set, family = stats::binomial())
  m_prev <- stats::glm(f_prev, data = fit_set, family = stats::binomial())

  ref_scores <- stats::predict(m_now, newdata = ref_set, type = "response")
  ref_auc <- pROC::auc(pROC::roc(ref_set[[outcome]], ref_scores, quiet = TRUE))
  ref_ci  <- pROC::ci.auc(pROC::roc(ref_set[[outcome]], ref_scores, quiet = TRUE))

  # Training support behind each level of each factor used by the model. A
  # scoring record that lands on a level carrying little training support is
  # scored on thin evidence, and the quality-control module reports it.
  model_vars <- all.vars(f_now)[-1]
  support <- purrr::map_dfr(model_vars, function(v) {
    if (!is.factor(fit_set[[v]])) return(NULL)
    tibble::tibble(
      variable = v,
      level = names(table(fit_set[[v]])),
      n_train = as.integer(table(fit_set[[v]]))
    )
  })

  list(
    model            = m_now,
    model_previous   = m_prev,
    fit_set          = fit_set,
    reference_set    = ref_set,
    reference_scores = as.numeric(ref_scores),
    reference_auc    = as.numeric(ref_auc),
    reference_auc_ci = as.numeric(ref_ci)[c(1, 3)],
    reference_rate   = mean(ref_set[[outcome]]),
    training_support = support,
    n_fit            = nrow(fit_set),
    n_reference      = nrow(ref_set),
    contract         = contract$findings
  )
}

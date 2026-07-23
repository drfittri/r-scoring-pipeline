# ==============================================================================
# 01_prep.R  PREPARATION OF AN ALREADY-PREPARED DELIVERY
# ==============================================================================
# Upstream owns cleaning. This module does only what a scoring run must do to
# make a delivery model-ready, and it asserts that nothing was lost doing it.
# Any transformation that would alter a record's meaning belongs upstream, not
# here.
# ==============================================================================

#' Type and level harmonisation for scoring
#'
#' @param df data frame passing the input contract
#' @param cfg parsed run configuration
#' @param ref optional reference frame whose factor levels are imposed, so that
#'   a cohort missing a level still scores under the model's coding
#' @return data frame with the row count of the input preserved
prep_frame <- function(df, cfg, ref = NULL) {

  n_in <- nrow(df)

  num_vars <- names(cfg$contract$numeric_ranges)
  chr_vars <- setdiff(
    names(df)[vapply(df, is.character, logical(1))],
    cfg$data$id_column
  )

  out <- df
  for (v in num_vars) {
    if (v %in% names(out)) out[[v]] <- suppressWarnings(as.numeric(out[[v]]))
  }
  for (v in chr_vars) {
    out[[v]] <- factor(out[[v]])
  }

  # Impose the training frame's factor coding. Without this, a cohort in which
  # a level happens not to occur would be coded differently from the model that
  # scores it, and predict() would either fail or return a silently different
  # quantity.
  if (!is.null(ref)) {
    for (v in intersect(names(out), names(ref))) {
      if (is.factor(ref[[v]])) {
        out[[v]] <- factor(as.character(out[[v]]), levels = levels(ref[[v]]))
      }
    }
  }

  stopifnot(
    "row count changed during preparation" = nrow(out) == n_in
  )
  out
}

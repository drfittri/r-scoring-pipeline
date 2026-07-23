# ==============================================================================
# 00_contract.R  INPUT DATA CONTRACT
# ==============================================================================
# Every dataset entering the pipeline is checked against the contract declared
# in run_config.yml before anything is fitted or scored. The contract states
# what the upstream team has agreed to deliver; a breach is an upstream defect
# and is reported as such rather than repaired in place.
# ==============================================================================

#' Check a dataset against the declared input contract
#'
#' @param df data frame to check
#' @param cfg parsed run configuration
#' @param label short name of the dataset, used in messages
#' @return a list with `passed` (logical) and `findings` (data frame)
check_contract <- function(df, cfg, label) {

  ct <- cfg$contract
  findings <- list()

  add <- function(check, status, detail) {
    findings[[length(findings) + 1]] <<- tibble::tibble(
      dataset = label, check = check, status = status, detail = detail
    )
  }

  # ---- 1. required columns present -----------------------------------------
  missing_cols <- setdiff(ct$required_columns, names(df))
  if (length(missing_cols) == 0) {
    add("required_columns", "PASS",
        sprintf("all %d declared columns present", length(ct$required_columns)))
  } else {
    add("required_columns", "FAIL",
        paste("absent from delivery:", paste(missing_cols, collapse = ", ")))
  }

  # ---- 2. unique key --------------------------------------------------------
  key <- ct$unique_key
  if (key %in% names(df)) {
    n_dup <- sum(duplicated(df[[key]]))
    add("unique_key",
        if (n_dup == 0) "PASS" else "FAIL",
        sprintf("%d duplicated values of %s", n_dup, key))
  }

  # ---- 3. numeric ranges ----------------------------------------------------
  for (v in names(ct$numeric_ranges)) {
    if (!v %in% names(df)) next
    rng <- ct$numeric_ranges[[v]]
    x <- suppressWarnings(as.numeric(df[[v]]))
    n_out <- sum(!is.na(x) & (x < rng[[1]] | x > rng[[2]]))
    add(paste0("range_", v),
        if (n_out == 0) "PASS" else "FAIL",
        sprintf("%d values outside [%s, %s]", n_out, rng[[1]], rng[[2]]))
  }

  # ---- 4. permitted factor levels ------------------------------------------
  # An unexpected level is a hard breach. A permitted level that is simply
  # absent from this delivery is not: cohorts vary in composition, and the
  # drift check is the instrument for that question, not the contract.
  for (v in names(ct$allowed_levels)) {
    if (!v %in% names(df)) next
    allowed <- unlist(ct$allowed_levels[[v]])
    observed <- unique(as.character(df[[v]]))
    unexpected <- setdiff(observed, allowed)
    add(paste0("levels_", v),
        if (length(unexpected) == 0) "PASS" else "FAIL",
        if (length(unexpected) == 0) {
          sprintf("%d of %d permitted levels present",
                  length(intersect(observed, allowed)), length(allowed))
        } else {
          paste("levels not in contract:", paste(unexpected, collapse = ", "))
        })
  }

  # ---- 5. missingness -------------------------------------------------------
  miss <- vapply(df, function(col) mean(is.na(col)), numeric(1))
  worst <- names(which.max(miss))
  add("missingness",
      if (max(miss) <= ct$max_missing_proportion) "PASS" else "FAIL",
      sprintf("highest column missingness %.2f%% (%s); limit %.2f%%",
              100 * max(miss), worst, 100 * ct$max_missing_proportion))

  out <- dplyr::bind_rows(findings)
  list(passed = !any(out$status == "FAIL"), findings = out)
}

# ==============================================================================
# 08_escalation.R  ESCALATION NOTE
# ==============================================================================
# What the pipeline writes instead of a client deliverable when a pre-handoff
# check fails. The note is addressed to the senior analyst, states which check
# fired and on what statistic, and proposes the next action. It does not
# attempt a diagnosis the scoring output cannot support.
# ==============================================================================

write_escalation <- function(scored, qc, cfg, run, out_path) {

  failed <- qc$verdict %>% dplyr::filter(family == "pre-handoff", status == "FAIL")
  warned <- qc$verdict %>% dplyr::filter(family == "pre-handoff", status == "WARN")

  feat <- qc$detail$feature_psi
  worst <- feat[1, ]
  lv <- qc$detail$worst_feature_levels

  lines <- c(
    "SCORING RUN HELD",
    strrep("=", 78),
    "",
    sprintf("To          %s", cfg$client$reviewer),
    sprintf("From        %s", cfg$client$analyst),
    sprintf("Client      %s", cfg$client$name),
    sprintf("Cohort      %s (%s records delivered)", run$cohort_label,
            format(scored$n_in, big.mark = ",")),
    sprintf("Model       %s version %s", cfg$model$id, cfg$model$version),
    sprintf("Run         %s at %s", run$run_id, run$run_timestamp),
    "",
    strrep("-", 78),
    "STATUS",
    strrep("-", 78),
    "",
    sprintf("%d of %d pre-handoff checks failed. No client deck or workbook has been",
            nrow(failed), sum(qc$verdict$family == "pre-handoff")),
    "written for this cohort. The scoring output exists and is retained, but it is",
    "not released.",
    "",
    strrep("-", 78),
    "CHECKS THAT FAILED",
    strrep("-", 78),
    ""
  )

  for (i in seq_len(nrow(failed))) {
    r <- failed[i, ]
    lines <- c(lines,
               sprintf("%d. %s", r$n, r$check),
               sprintf("   observed   %s", r$statistic),
               sprintf("   criterion  %s", r$threshold),
               sprintf("   detail     %s", r$detail),
               "")
  }

  if (nrow(warned) > 0) {
    lines <- c(lines, strrep("-", 78), "CHECKS CARRYING A REVIEW FLAG", strrep("-", 78), "")
    for (i in seq_len(nrow(warned))) {
      r <- warned[i, ]
      lines <- c(lines, sprintf("%d. %s: %s", r$n, r$check, r$statistic), "")
    }
  }

  lines <- c(lines,
             strrep("-", 78),
             "WHERE THE MOVEMENT SITS",
             strrep("-", 78),
             "",
             sprintf("The largest single input movement is in %s, at a population stability",
                     worst$variable),
             sprintf("index of %.3f against a review threshold of %.2f.",
                     worst$psi, cfg$qc$psi_warn),
             "")

  if (!is.null(lv)) {
    lines <- c(lines,
               sprintf("Composition of %s, reference against cohort:", worst$variable),
               "",
               sprintf("  %-24s %12s %12s %14s", "level", "reference %", "cohort %", "PSI share"))
    for (i in seq_len(nrow(lv))) {
      lines <- c(lines, sprintf("  %-24s %11.1f%% %11.1f%% %14.3f",
                                lv$level[i], lv$reference_pct[i], lv$cohort_pct[i],
                                lv$contribution[i]))
    }
    lines <- c(lines, "")
  }

  lines <- c(lines,
             strrep("-", 78),
             "WHAT THE SCORING OUTPUT DOES AND DOES NOT ESTABLISH",
             strrep("-", 78),
             "",
             "The checks establish that this cohort's input distribution differs from the",
             "distribution the model was fitted on, by a margin above the agreed release",
             "criterion. They do not establish the cause. A movement of this size is",
             "consistent with at least three explanations, which the scoring output alone",
             "cannot separate:",
             "",
             "  a. a genuine shift in the customer base over the period",
             "  b. a change in how the source system records the affected field",
             "  c. a defect in the extract or in the mapping applied upstream",
             "",
             "Explanations b and c would leave realised churn unchanged while lowering",
             "predicted risk. Explanation a would not. The distinction is testable against",
             "the source system and is not testable here.",
             "",
             strrep("-", 78),
             "PROPOSED NEXT ACTIONS",
             strrep("-", 78),
             "",
             sprintf("1. Ask the data owner whether the coding of %s changed in the period",
                     worst$variable),
             "   covered by this extract, including any migration or remapping.",
             "2. Reconcile the affected field against the source system for a sample of",
             "   records, rather than against the previous extract, which would carry the",
             "   same defect if one exists.",
             "3. Hold the retention contact list. Acting on it now would under-contact the",
             "   affected segment, and the size of that error is not yet known.",
             "4. Once the field is confirmed or corrected, rerun this configuration. No",
             "   change to the model is proposed at this stage.",
             "",
             strrep("=", 78),
             sprintf("Generated automatically by the scoring pipeline at %s.", run$run_timestamp),
             "This note is the deliverable for a held run. It requires senior review before",
             "it is sent to the client."
  )

  writeLines(lines, out_path)
  out_path
}

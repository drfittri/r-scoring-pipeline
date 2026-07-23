# ==============================================================================
# COHORT CONSTRUCTION (run once, offline)
# ==============================================================================
# Splits the public Telco customer churn extract into three files that stand in
# for the artefacts a scoring analyst actually receives:
#
#   data/train_reference.csv  training frame; also the reference distribution
#                             against which later cohorts are compared
#   data/cohort_A.csv         a clean monthly scoring cohort
#   data/cohort_B.csv         the same cohort after an upstream contract recode
#                             fault has been introduced
#
# The fault in cohort_B is documented here and nowhere else in the pipeline.
# The quality-control module has no knowledge of it and must detect it from the
# scoring output alone.
# ==============================================================================

suppressPackageStartupMessages({
  library(tidyverse)
})

set.seed(20260723)

raw <- read_csv("data-raw/telco.csv", show_col_types = FALSE)

# ---- minimal harmonisation -------------------------------------------------
# TotalCharges arrives as character because 11 records with tenure 0 carry a
# blank. Those records are new accounts and are excluded from the modelling
# frame rather than imputed.

dat <- raw %>%
  mutate(
    TotalCharges = suppressWarnings(as.numeric(TotalCharges)),
    SeniorCitizen = factor(SeniorCitizen, levels = c(0, 1), labels = c("No", "Yes")),
    churn = if_else(Churn == "Yes", 1L, 0L)
  ) %>%
  filter(!is.na(TotalCharges)) %>%
  select(-Churn) %>%
  rename(customer_id = customerID)

cat("Usable records:", nrow(dat), "\n")

# ---- three-way split -------------------------------------------------------

idx <- sample(seq_len(nrow(dat)))
n <- nrow(dat)
i_train <- idx[1:floor(0.60 * n)]
i_a     <- idx[(floor(0.60 * n) + 1):floor(0.80 * n)]
i_b     <- idx[(floor(0.80 * n) + 1):n]

train    <- dat[i_train, ]
cohort_a <- dat[i_a, ]
cohort_b <- dat[i_b, ]

# ---- inject the upstream fault into cohort B -------------------------------
# Scenario: a billing-system migration remaps contract codes. A subset of
# accounts that are month-to-month in reality arrive labelled "Two year".
# Month-to-month status is the strongest single churn predictor in this frame,
# so the recode lowers predicted risk while leaving realised churn unchanged.

fault_pool <- which(cohort_b$Contract == "Month-to-month")
n_fault <- floor(0.55 * length(fault_pool))
fault_idx <- sample(fault_pool, n_fault)

cohort_b_faulted <- cohort_b
cohort_b_faulted$Contract[fault_idx] <- "Two year"

cat("cohort_B records affected by the recode:", n_fault,
    sprintf("(%.1f%% of cohort)\n", 100 * n_fault / nrow(cohort_b)))

# ---- write -----------------------------------------------------------------

dir.create("data", showWarnings = FALSE)
write_csv(train, "data/train_reference.csv")
write_csv(cohort_a, "data/cohort_A.csv")
write_csv(cohort_b_faulted, "data/cohort_B.csv")

# Realised outcomes are held separately. At scoring time the analyst does not
# hold them; they mature later and enable the back-test checks.
write_csv(cohort_a %>% select(customer_id, churn), "data/cohort_A_outcomes.csv")
write_csv(cohort_b %>% select(customer_id, churn), "data/cohort_B_outcomes.csv")

# The scoring cohorts themselves must not carry the outcome column.
write_csv(cohort_a %>% select(-churn), "data/cohort_A.csv")
write_csv(cohort_b_faulted %>% select(-churn), "data/cohort_B.csv")

# The same records with the contract field as it should have arrived. This file
# exists only so that the cost of the fault can be quantified against a
# controlled counterfactual: identical customers, one field different. It is
# not available to the pipeline at scoring time and plays no part in detection.
write_csv(cohort_b %>% select(-churn), "data/cohort_Bfixed.csv")
write_csv(cohort_b %>% select(customer_id, churn), "data/cohort_Bfixed_outcomes.csv")

cat("\nWritten:\n")
cat("  data/train_reference.csv  n =", nrow(train), "\n")
cat("  data/cohort_A.csv         n =", nrow(cohort_a), "\n")
cat("  data/cohort_B.csv         n =", nrow(cohort_b_faulted), "\n")

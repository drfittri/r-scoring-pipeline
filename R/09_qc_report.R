# ==============================================================================
# 09_qc_report.R  QUALITY-CONTROL REPORT
# ==============================================================================
# A standalone HTML record of the checks, written on every run including a held
# one. The deck is for the client; this is for the reviewer and for whoever
# opens the run six months later.
# ==============================================================================

esc <- function(x) {
  x <- as.character(x)
  x <- gsub("&", "&amp;", x, fixed = TRUE)
  x <- gsub("<", "&lt;", x, fixed = TRUE)
  gsub(">", "&gt;", x, fixed = TRUE)
}

badge <- function(s) {
  sprintf('<span class="badge %s">%s</span>', tolower(s), s)
}

qc_report_html <- function(scored, fitted, qc, cfg, run, outputs, out_path) {

  v <- qc$verdict
  rows <- paste(vapply(seq_len(nrow(v)), function(i) {
    sprintf('<tr><td class="num">%d</td><td><b>%s</b></td><td class="fam">%s</td><td>%s</td><td class="mono">%s</td><td class="crit">%s</td></tr>
             <tr class="detail"><td></td><td colspan="5">%s</td></tr>',
            v$n[i], esc(v$check[i]), esc(v$family[i]), badge(v$status[i]),
            esc(v$statistic[i]), esc(v$threshold[i]), esc(v$detail[i]))
  }, character(1)), collapse = "\n")

  feat <- qc$detail$feature_psi
  feat_rows <- paste(vapply(seq_len(nrow(feat)), function(i) {
    w <- min(100, 100 * feat$psi[i] / max(0.35, max(feat$psi)))
    sprintf('<tr><td>%s</td><td class="mono">%.4f</td><td>%s</td><td class="barcell"><span class="bar %s" style="width:%.1f%%"></span></td></tr>',
            esc(feat$variable[i]), feat$psi[i], badge(feat$status[i]),
            tolower(feat$status[i]), w)
  }, character(1)), collapse = "\n")

  lv <- qc$detail$worst_feature_levels
  lv_block <- if (is.null(lv)) "" else {
    lv_rows <- paste(vapply(seq_len(nrow(lv)), function(i) {
      sprintf('<tr><td>%s</td><td class="mono">%.1f%%</td><td class="mono">%.1f%%</td><td class="mono">%+.4f</td></tr>',
              esc(lv$level[i]), lv$reference_pct[i], lv$cohort_pct[i], lv$contribution[i])
    }, character(1)), collapse = "\n")
    sprintf('<h2>Composition of %s</h2>
             <p>Where the movement in the largest-moving predictor actually sits.</p>
             <div class="scroll"><table class="tbl"><thead><tr><th>Level</th><th>Reference</th><th>Cohort</th><th>PSI contribution</th></tr></thead><tbody>%s</tbody></table></div>',
            esc(feat$variable[1]), lv_rows)
  }

  cal_block <- if (is.null(qc$detail$calibration)) {
    '<p class="note">Outcomes for this cohort have not matured, so the back-test family did not run. Calibration and discrimination become computable once the observation window closes.</p>'
  } else {
    cal <- qc$detail$calibration
    cal_rows <- paste(vapply(seq_len(nrow(cal)), function(i) {
      sprintf('<tr><td class="num">%d</td><td class="mono">%d</td><td class="mono">%.3f</td><td class="mono">%.3f</td><td class="mono">%+.3f</td></tr>',
              cal$decile[i], cal$n[i], cal$expected[i], cal$observed[i],
              cal$expected[i] - cal$observed[i])
    }, character(1)), collapse = "\n")
    sprintf('<div class="scroll"><table class="tbl"><thead><tr><th>Decile</th><th>n</th><th>Mean predicted</th><th>Realised</th><th>Gap</th></tr></thead><tbody>%s</tbody></table></div>
             <p class="note">Hosmer and Lemeshow statistic %.2f on %d degrees of freedom, p = %.4f.</p>',
            cal_rows, qc$detail$hosmer_lemeshow$statistic,
            qc$detail$hosmer_lemeshow$df, qc$detail$hosmer_lemeshow$p_value)
  }

  ct <- scored$contract$findings
  ct_rows <- paste(vapply(seq_len(nrow(ct)), function(i) {
    sprintf('<tr><td>%s</td><td>%s</td><td>%s</td></tr>',
            esc(ct$check[i]), badge(ct$status[i]), esc(ct$detail[i]))
  }, character(1)), collapse = "\n")

  out_rows <- paste(vapply(names(outputs), function(nm) {
    if (is.null(outputs[[nm]])) return("")
    sprintf('<tr><td>%s</td><td class="mono">%s</td><td class="mono">%s</td></tr>',
            esc(nm), esc(outputs[[nm]]), esc(file_digest(outputs[[nm]])))
  }, character(1)), collapse = "\n")

  gate_class <- if (qc$release) "open" else "closed"
  gate_text <- if (qc$release) {
    sprintf("Release gate open. %d pre-handoff checks cleared%s. Client deliverables written and held for senior sign-off.",
            sum(v$family == "pre-handoff"),
            if (qc$n_warn > 0) sprintf(", %d carrying a review flag", qc$n_warn) else "")
  } else {
    sprintf("Release gate closed. %d pre-handoff check%s failed. No client deliverable was written; an escalation note was raised instead.",
            qc$n_fail, if (qc$n_fail == 1) "" else "s")
  }

  html <- sprintf('<!DOCTYPE html>
<html lang="en"><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>Quality control %s | run %s</title>
<style>
:root{--ink:#1c2126;--teal:#0e5f7a;--grey:#5a636b;--line:#e2e8ec;--bg:#ffffff;--soft:#f6f8f9;}
@media (prefers-color-scheme: dark){:root{--ink:#e8edf1;--teal:#7fc3da;--grey:#9aa5ad;--line:#2b333a;--bg:#14181c;--soft:#1b2126;}}
*{box-sizing:border-box}
body{margin:0;background:var(--bg);color:var(--ink);font:15px/1.55 -apple-system,BlinkMacSystemFont,"Helvetica Neue",Arial,sans-serif;}
.wrap{max-width:1080px;margin:0 auto;padding:38px 22px 80px}
h1{font-size:27px;margin:0 0 4px;color:var(--teal);letter-spacing:-.4px}
h2{font-size:17px;margin:34px 0 8px;padding-bottom:5px;border-bottom:1px solid var(--line)}
p{margin:8px 0}
.sub{color:var(--grey);font-size:14px;margin:0 0 18px}
.meta{display:flex;flex-wrap:wrap;gap:8px 26px;font-size:13px;color:var(--grey);
      border-top:1px solid var(--line);border-bottom:1px solid var(--line);padding:11px 0;margin:16px 0 26px}
.meta b{color:var(--ink);font-weight:600}
.gate{border-radius:6px;padding:13px 16px;font-size:14.5px;font-weight:600;margin:18px 0 4px}
.gate.open{background:#dff0e6;color:#215c3d;border-left:4px solid #2f7a52}
.gate.closed{background:#f7d6d6;color:#7d1c1c;border-left:4px solid #a32222}
.scroll{overflow-x:auto;margin-top:10px}
.tbl{width:100%%;min-width:640px;border-collapse:collapse;font-size:13.5px}
.tbl th{text-align:left;font-size:11px;text-transform:uppercase;letter-spacing:.6px;
        color:var(--teal);border-bottom:1.5px solid var(--line);padding:7px 9px}
.tbl td{padding:7px 9px;border-bottom:1px solid var(--line);vertical-align:top}
.tbl tr.detail td{border-bottom:1px solid var(--line);color:var(--grey);font-size:12.5px;padding-top:0}
.num{color:var(--grey);width:26px}
.fam{color:var(--grey);font-size:12.5px;white-space:nowrap}
.crit{color:var(--grey);font-size:12.5px}
.mono{font-family:ui-monospace,SFMono-Regular,Menlo,monospace;font-size:12.5px}
.badge{display:inline-block;font-size:10.5px;font-weight:700;letter-spacing:.5px;
       padding:2px 7px;border-radius:3px;white-space:nowrap}
.badge.pass{background:#dff0e6;color:#2f7a52}
.badge.warn{background:#fbe8cf;color:#b45309}
.badge.fail{background:#f7d6d6;color:#a32222}
.barcell{width:34%%}
.bar{display:block;height:9px;border-radius:2px;background:#7fb3c4}
.bar.warn{background:#b45309}.bar.fail{background:#a32222}
.note{color:var(--grey);font-size:13px}
footer{margin-top:44px;padding-top:14px;border-top:1px solid var(--line);color:var(--grey);font-size:12.5px}
</style></head><body><div class="wrap">

<h1>Quality control of the scoring output</h1>
<p class="sub">%s &middot; cohort %s &middot; model %s version %s</p>

<div class="meta">
  <span><b>Run</b> %s</span>
  <span><b>Timestamp</b> %s</span>
  <span><b>Delivered</b> %s records</span>
  <span><b>Scored</b> %s records</span>
  <span><b>Analyst</b> %s</span>
</div>

<div class="gate %s">%s</div>

<h2>Check results</h2>
<p>The pre-handoff family runs at scoring time and gates release. The back-test family requires realised outcomes and reports on the model rather than on the delivery.</p>
<div class="scroll"><table class="tbl"><thead><tr><th>#</th><th>Check</th><th>Family</th><th>Status</th><th>Observed</th><th>Release criterion</th></tr></thead>
<tbody>%s</tbody></table></div>

<h2>Movement in the inputs since training</h2>
<p>Population stability index by predictor, against the frame the model was fitted on. Review threshold %.2f, investigation threshold %.2f.</p>
<div class="scroll"><table class="tbl"><thead><tr><th>Predictor</th><th>PSI</th><th>Status</th><th></th></tr></thead><tbody>%s</tbody></table></div>

%s

<h2>Calibration on matured outcomes</h2>
%s

<h2>Input data contract</h2>
<p>Checked on the delivery before any model was applied.</p>
<div class="scroll"><table class="tbl"><thead><tr><th>Clause</th><th>Status</th><th>Detail</th></tr></thead><tbody>%s</tbody></table></div>

<h2>Artefacts written by this run</h2>
<div class="scroll"><table class="tbl"><thead><tr><th>Artefact</th><th>Path</th><th>SHA-256 (first 16)</th></tr></thead><tbody>%s</tbody></table></div>

<footer>
Generated by 09_qc_report.R on %s. %s, %s.<br>
Configuration digest %s &middot; cohort digest %s.<br>
This report is produced on every run, including a run that was held.
</footer>
</div></body></html>',
    esc(run$cohort_label), esc(run$run_id),
    esc(cfg$client$name), esc(run$cohort_label), esc(cfg$model$id), esc(cfg$model$version),
    esc(run$run_id), esc(run$run_timestamp),
    format(scored$n_in, big.mark = ","), format(nrow(scored$scores), big.mark = ","),
    esc(cfg$client$analyst),
    gate_class, esc(gate_text),
    rows,
    cfg$qc$psi_warn, cfg$qc$psi_fail, feat_rows,
    lv_block,
    cal_block,
    ct_rows,
    out_rows,
    esc(run$run_timestamp), esc(run$r_version), esc(R.version$platform),
    esc(run$config_sha), esc(run$input_sha)
  )

  writeLines(html, out_path)
  out_path
}

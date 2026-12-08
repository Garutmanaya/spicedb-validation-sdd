#!/usr/bin/env bash
# Report helpers for verify.sh and run_checks.sh.

# report_init initializes report files and metadata.
# Args: report_dir
report_init() {
  local report_dir="$1"
  local ts
  ts="$(date -u +%Y%m%dT%H%M%SZ)"
  mkdir -p "${report_dir}"
  REPORT_FILE="${report_dir}/verify-${ts}.log"
  RESULTS_TSV="${report_dir}/verify-${ts}.tsv"
  REPORT_JSON="${report_dir}/verify-${ts}.jsonl"
  REPORT_MD="${report_dir}/verify-${ts}.md"
  META_TSV="${report_dir}/verify-${ts}.meta.tsv"
  BENCHMARK_FILE="${report_dir}/verify-${ts}.benchmark.md"
  printf 'id\tstatus\texpected\tactual\n' > "${RESULTS_TSV}"
  : > "${REPORT_JSON}"
  : > "${META_TSV}"
  printf 'verify_started=%s\n' "${ts}" > "${REPORT_FILE}"
}

# report_meta records a metadata key/value pair.
# Args: key value
report_meta() {
  local key="$1" value="$2"
  local safe
  safe="${value//$'\t'/ }"
  safe="${safe//$'\n'/ }"
  printf '%s\t%s\n' "${key}" "${safe}" >> "${META_TSV}"
}

# report_redact redacts known secret values from stdin when available.
report_redact() {
  if declare -F redact_stream > /dev/null 2>&1; then
    redact_stream
  else
    cat
  fi
}

# report_record records a result.
# Args: id status expected actual
report_record() {
  local id="$1" status="$2" expected="$3" actual="$4"
  local safe_actual safe_expected
  safe_actual="${actual//$'\t'/ }"
  safe_actual="${safe_actual//$'\n'/; }"
  safe_expected="${expected//$'\t'/ }"
  safe_expected="${safe_expected//$'\n'/; }"
  printf '%s\t%s\t%s\t%s\n' "${id}" "${status}" "${safe_expected}" "${safe_actual}" >> "${RESULTS_TSV}"
  printf '[%s] %s - %s\n' "${status}" "${id}" "${safe_actual}" >> "${REPORT_FILE}"
  python3 - "${REPORT_JSON}" "${id}" "${status}" "${safe_expected}" "${safe_actual}" << 'PY'
import json,sys,datetime
path,id_,status,expected,actual=sys.argv[1:6]
obj={"ts":datetime.datetime.now(datetime.timezone.utc).isoformat().replace("+00:00","Z"),"id":id_,"status":status,"expected":expected,"actual":actual}
with open(path,"a",encoding="utf-8") as f:
    f.write(json.dumps(obj,ensure_ascii=True)+"\n")
PY
}

# report_benchmark records benchmark markdown evidence.
# Args: markdown_file
report_benchmark() {
  local source="$1"
  if [[ -f "${source}" && "${source}" != "${BENCHMARK_FILE}" ]]; then
    cp "${source}" "${BENCHMARK_FILE}"
  fi
}

# report_summary prints summary counts.
# Args: none
report_summary() {
  local pass fail blocked
  pass=$(awk -F'\t' 'NR>1 && $2=="PASS"{c++} END{print c+0}' "${RESULTS_TSV}")
  fail=$(awk -F'\t' 'NR>1 && $2=="FAIL"{c++} END{print c+0}' "${RESULTS_TSV}")
  blocked=$(awk -F'\t' 'NR>1 && $2=="BLOCKED"{c++} END{print c+0}' "${RESULTS_TSV}")
  printf 'Summary: PASS=%s FAIL=%s BLOCKED=%s\n' "${pass}" "${fail}" "${blocked}" | tee -a "${REPORT_FILE}"
  [[ ${fail} -eq 0 && ${blocked} -eq 0 ]]
}

# report_finalize renders the Markdown report, redacts, scans for leaks, and returns status.
# Args: none
report_finalize() {
  local tmp_md="$REPORT_MD.tmp"
  local pass fail blocked
  pass=$(awk -F'\t' 'NR>1 && $2=="PASS"{c++} END{print c+0}' "${RESULTS_TSV}")
  fail=$(awk -F'\t' 'NR>1 && $2=="FAIL"{c++} END{print c+0}' "${RESULTS_TSV}")
  blocked=$(awk -F'\t' 'NR>1 && $2=="BLOCKED"{c++} END{print c+0}' "${RESULTS_TSV}")
  python3 - "${META_TSV}" "${RESULTS_TSV}" "${BENCHMARK_FILE}" "${tmp_md}" "${pass}" "${fail}" "${blocked}" << 'PY'
import sys
meta_path, results_path, bench_path, out_path, passed, failed, blocked = sys.argv[1:8]
meta=[]
with open(meta_path, encoding="utf-8") as handle:
    for line in handle:
        key, _, value = line.rstrip("\n").partition("\t")
        if key:
            meta.append((key, value))
rows=[]
with open(results_path, encoding="utf-8") as handle:
    header=handle.readline()
    for line in handle:
        parts=line.rstrip("\n").split("\t")
        if len(parts) >= 4:
            rows.append(parts[:4])
def esc(value):
    return value.replace("|", "\\|").replace("\n", " ")
lines=[]
lines.append("# SpiceDB Authorization Validation Report")
lines.append("")
lines.append(f"Summary: **PASS={passed} FAIL={failed} BLOCKED={blocked}**")
lines.append("")
lines.append("## Metadata")
lines.append("")
lines.append("| Key | Value |")
lines.append("| --- | --- |")
for key, value in meta:
    lines.append(f"| {esc(key)} | {esc(value)} |")
lines.append("")
lines.append("## Results")
lines.append("")
lines.append("| ID | Status | Expected | Actual |")
lines.append("| --- | --- | --- | --- |")
for row in rows:
    lines.append("| " + " | ".join(esc(cell) for cell in row) + " |")
lines.append("")
lines.append("## Benchmark")
lines.append("")
try:
    with open(bench_path, encoding="utf-8") as handle:
        lines.append(handle.read().rstrip())
except OSError:
    lines.append("Benchmark not run.")
lines.append("")
lines.append("## Notes")
lines.append("")
lines.append("- No performance thresholds are defined; benchmark values are measurements only.")
lines.append("- Statuses reflect automated checks for this run.")
lines.append("")
with open(out_path, "w", encoding="utf-8") as handle:
    handle.write("\n".join(lines) + "\n")
PY
  local leak=0
  if ! report_redact < "${tmp_md}" > "${tmp_md}.redacted"; then
    leak=1
  fi
  if ! report_scan_for_secrets "${tmp_md}.redacted"; then
    leak=1
  fi
  mv "${tmp_md}.redacted" "${REPORT_MD}"
  rm -f "${tmp_md}"
  if [[ ${leak} -ne 0 ]]; then
    report_record "report.secret_leak" "FAIL" "no secrets in report" "secret material detected while finalizing report"
    printf 'Secret leakage detected in report output\n' >&2
    return 1
  fi
  [[ ${fail} -eq 0 && ${blocked} -eq 0 ]]
}

# report_scan_for_secrets scans a file for known secret values.
# Args: file_path
report_scan_for_secrets() {
  local file="$1"
  python3 - "${SPICEDB_SECRETS}" "${file}" << 'PY'
import os, sys
secrets_dir, target = sys.argv[1:3]
secrets=[]
for name in ("postgres_admin_password","spicedb_db_password","spicedb_api_key"):
    path=os.path.join(secrets_dir, name)
    try:
        with open(path, encoding="utf-8") as handle:
            value=handle.read().strip()
    except OSError:
        continue
    if value:
        secrets.append(value)
try:
    with open(target, encoding="utf-8", errors="ignore") as handle:
        data=handle.read()
except OSError:
    sys.exit(0)
for value in secrets:
    if value in data:
        sys.exit(1)
sys.exit(0)
PY
}

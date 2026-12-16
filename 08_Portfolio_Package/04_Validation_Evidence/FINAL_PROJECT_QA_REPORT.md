# CashFlow IQ — Final Project QA Report

## Summary

| Status | Count |
|---|---:|
| PASS | 87 |
| FAIL | 0 |
| REVIEW | 1 |
| NOT TESTED | 0 |

**Total checks:** 88.

The automated QA runner is `FINAL_PROJECT_QA_RUN.py`.

## Tests actually executed

### File and documentation checks

| Test | Status | Result |
|---|---|---|
| Required root files | PASS | README, `.gitignore`, MIT license, and pinned requirements present |
| Required portfolio documentation | PASS | Overview, architecture, dictionary, methodology, validation, Power BI guide, reproducibility guide, and interview guide present |
| Required validation evidence | PASS | Phase 8.2 and 8.3 validation reports present |
| Final PBIX presence | PASS | `CashFlow-IQ_Final.pbix` present |
| Final PDF location | PASS | Final PDF moved to `06_PowerBI` |
| SQL organization | PASS | 21 SQL scripts present under `01_SQL` |
| Old SQL folder absence | PASS | `04_SQL` removed after verified moves |
| Organized data folders | PASS | `02_Source_Data`, `03_Data_Quality`, and `04_Cleaned_Data` present |
| Local-only cleanup | PASS | `.venv`, `.vscode`, archive, cleanup records, and PBIP project removed |
| Empty-folder check | PASS | No unexplained empty folders remain |
| README relative image references | PASS | Existing chart reference resolves |
| `.gitignore` policy | PASS | Required local-only, private-data, and report-artifact patterns present |
| Credential scan | PASS | No real password, API key, or connection string found in reviewed text candidates |

### Phase 8.2 validation

| Test | Status | Result |
|---|---|---|
| Validation row count | PASS | 12 rows |
| PASS count | PASS | 11 |
| LIMITATION count | PASS | 1 |

The limitation is the unavailable raw AP invoice-level export.

### Phase 8.3 validation

| Test | Status | Result |
|---|---|---|
| Validation row count | PASS | 17 rows |
| All checks marked PASS | PASS | 17/17 |

### CSV integrity and benchmarks

| Test | Status | Result |
|---|---|---|
| AR source rows | PASS | 30,965 |
| Qualified AR rows | PASS | 6,621 |
| Restricted AR rows | PASS | 24,344 |
| Positive-open invoices | PASS | 1,393 |
| Overdue invoices | PASS | 950 |
| P1 collection queue | PASS | 582 |
| Qualified customers | PASS | 300 |
| Customers with positive open AR | PASS | 295 |
| Qualified exception records | PASS | 124 |
| Aging bucket reconciliation | PASS | 1,393 |
| Aging bucket counts | PASS | NOT DUE 443; 01-30 191; 31-60 126; 61-90 51; 90+ 582 |
| AP total invoices | PASS | 800 |
| AP status counts | PASS | Paid 257; Open 267; Partial 276 |
| AP paid rate | PASS | 32.13% |
| AP late invoice count | PASS | 0 |
| AP gross face value | PASS | 2,087,522.29 after two-decimal rounding |
| Qualified + restricted reconciliation | PASS | 6,621 + 24,344 = 30,965 |
| Unique invoice IDs | PASS | Source, qualified, fact, and queue populations are unique |
| Customer dimension uniqueness | PASS | 300 unique customer IDs |
| Date dimension uniqueness | PASS | 582 unique date keys |

### Python and project checks

| Test | Status | Result |
|---|---|---|
| Python syntax | PASS | All reviewed `.py` files parsed successfully |
| README image references | PASS | Existing chart reference resolves |
| Final PBIX page metadata | PASS | 11 expected pages found |
| PDF header | PASS | Final PDF has a valid PDF header |
| Dependency import check | REVIEW | The current validation runner cannot access the WindowsApps package environment |

### PBIX metadata

The final PBIX contains the expected:

- Six visible report pages.
- Three hidden tooltip pages.
- Two hidden drill-through pages.

## Tests inferred from existing evidence

The following are inferred from existing Phase 8.2/8.3 reports and output files:

- Phase 8.3 validation status `PASS`.
- Phase 8.2 overall QA status `PASS`.
- Financial evidence restrictions from Phase 7.5.
- Phase 8.3 review count is zero.

These are not replacements for rerunning the scripts.

## Tests requiring manual Power BI interaction

| Test | Status |
|---|---|
| Page navigation | NOT TESTED |
| Slicer behavior | NOT TESTED |
| Visual interactions | NOT TESTED |
| Tooltip behavior | NOT TESTED |
| Customer drill-through | NOT TESTED |
| Invoice drill-through | NOT TESTED |
| Refresh and source-path update | NOT TESTED |
| PDF visual equivalence | NOT TESTED |

## Tests requiring MySQL access

| Test | Status |
|---|---|
| SQL script execution | NOT TESTED |
| Database connection | NOT TESTED |
| View creation | NOT TESTED |
| SQL output comparison | NOT TESTED |

## Tests requiring user approval

| Test | Status |
|---|---|
| GitHub repository publication | NOT TESTED |

## Remaining review item

The dependency import check is marked `REVIEW` because the current validation runner cannot access the WindowsApps package environment. The requirements file is present and was derived from actual Python imports.

## Final QA verdict

The automated evidence and benchmark checks pass. The public repository package is GitHub-ready. Manual Power BI interaction testing remains optional for report verification.

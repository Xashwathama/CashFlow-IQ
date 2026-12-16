# CashFlow IQ — Code Quality Audit

## Scope

The audit reviewed Python scripts under `05_Python_EDA`, including database connection, profiling, EDA, KPI, and Phase 8 scripts.

## Findings

### Credential handling

- Database scripts prompt for username and password using `input()` and `getpass()`.
- No real password or connection string was found in the reviewed scripts.
- `02_Business_EDA.py` and `Export.py` support environment variables for MySQL host and password.

### Dependencies

The current `requirements.txt` contains the packages used by the reviewed scripts:

- pandas
- numpy
- matplotlib
- seaborn
- SQLAlchemy
- PyMySQL
- openpyxl

The file does not pin versions.

### Path handling

The Phase 8.2 and Phase 8.3 primary scripts resolve paths relative to their own location.

Legacy scripts contain older machine-specific paths:

- `01_scripts/02_Business_EDA.py`
- `01_scripts/Export.py`
- `01_scripts/Phase_8_3_AR_Independent_QA.py` (fixed)
- `01_scripts/Phase_8.2_format.py`
- `01_scripts/Phase_8_EDA.py`

The Phase 8.3 independent QA script was changed to resolve `BASE` relative to `__file__` and to fail explicitly if its required input is missing.

### Input checks

The primary Phase 8.2 and Phase 8.3 scripts check required input folders and files.

The independent QA script now checks the required Phase 8.2 input file explicitly.

### Error handling

Primary Phase 8 scripts raise explicit `FileNotFoundError` or `ValueError` errors for missing inputs or invalid population assumptions.

Database scripts surface connection errors rather than silently replacing them with fallback data.

### Duplicate code

Several older EDA scripts duplicate helper logic. These scripts were retained because their downstream dependencies were not fully established.

### Naming and legacy files

The workspace contains older script versions and format scripts. They were not deleted during this audit.

## Change performed

`05_Python_EDA/01_scripts/Phase_8_3_AR_Independent_QA.py`:

- Replaced the earlier machine-specific path with `Path(__file__).resolve().parent.parent`.
- Added an explicit required-input check.
- Created a pre-portability backup during the earlier cleanup phase; the archive was removed from the GitHub-ready workspace.

## Validation performed

The modified independent QA script was run from the current workspace.

| Output | Before | After |
|---|---:|---:|
| `QA_independent_AR_aging.csv` rows | 5 | 5 |
| `QA_independent_overdue_invoices.csv` rows | 950 | 950 |

The output SHA-256 hashes were unchanged:

- Aging summary: `3d6bd3d92fe51010c486beb07435245b5131fa7ae7bdf9667794b1a5308f9603`
- Overdue invoices: `3264410dd5f03fc31ed1977e9061837697178cf959c8c64dd49de927322220d5`

## Not changed

- No completed financial-evidence certification logic was changed.
- No Phase 8.2/8.3 analytical formula was changed.
- No legacy script was deleted.
- No source dataset was modified.

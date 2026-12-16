# CashFlow IQ — Reproducibility Guide

## Required environment

- Windows PowerShell
- Python 3
- The packages listed in `requirements.txt`
- MySQL only for database-dependent scripts
- Power BI Desktop only for report review and refresh

## 1. Create the Python environment

From the project root:

```powershell
python -m venv .venv
.\.venv\Scripts\Activate.ps1
python -m pip install -r requirements.txt
```

The current `requirements.txt` contains package names but no pinned versions.

## 2. Database-dependent work

The numbered SQL scripts in `01_SQL` are the database setup and validation sequence.

Do not rerun destructive or import scripts automatically. Before MySQL execution:

1. Confirm the target database is the copied project database.
2. Confirm the current MySQL account and permissions.
3. Review the numbered SQL scripts in order.
4. Do not expose credentials in SQL or documentation.
5. Do not overwrite source evidence.

The Python connection scripts prompt for MySQL username and password.

## 3. Phase 8.2 preparation

Run:

```powershell
python .\05_Python_EDA\01_scripts\Phase_8_2_Preparation.py
```

Inputs:

```text
05_Python_EDA/03_phase_8_input
```

Outputs:

```text
05_Python_EDA/05_phase_8_2_outputs
```

The script checks for required inputs and creates the output folder.

## 4. Phase 8.3 final analysis

Run:

```powershell
python .\05_Python_EDA\01_scripts\Phase_8_3_Analysis.py
```

Inputs:

```text
05_Python_EDA/05_phase_8_2_outputs
```

Outputs:

```text
05_Python_EDA/06_phase_8_3_outputs
```

The script uses a fixed reporting cutoff of 2026-06-30.

## 5. Independent AR QA

Run:

```powershell
python .\05_Python_EDA\01_scripts\Phase_8_3_AR_Independent_QA.py
```

The script resolves its base folder relative to its own location and writes independent QA outputs to Phase 8.3 outputs.

## 6. Validation comparison

After rerunning:

- Confirm qualified AR rows = 6,621.
- Confirm positive-open invoices = 1,393.
- Confirm overdue invoices = 950.
- Confirm P1 queue = 582.
- Confirm aging bucket counts:
  - NOT DUE: 443
  - 01-30 DAYS: 191
  - 31-60 DAYS: 126
  - 61-90 DAYS: 51
  - 90+ DAYS: 582
- Confirm Phase 8.3 validation status = PASS.
- Confirm no duplicate positive-open invoice IDs.
- Confirm no missing positive-open due dates.

Do not change actual results to force these benchmarks. Investigate discrepancies.

## 7. Power BI

Open `06_PowerBI/CashFlow-IQ_Final.pbix` in Power BI Desktop.

Before refresh:

1. Review source paths.
2. Confirm the Phase 8.2 and Phase 8.3 CSV paths.
3. Refresh and compare row counts.
4. Review privacy and credential prompts.
5. Test page navigation, slicers, tooltips, and drill-through manually.

Do not claim visual interaction testing unless it was performed in Power BI Desktop.

## 8. Publication review

Before publishing:

- Keep raw source datasets private.
- Keep PBIX/PDF artifacts private until owner approval.
- Keep `.venv`, caches, editor settings, logs, and temporary files out of Git.
- Confirm a license with the owner.
- Review the final QA report.
- Do not publish credentials or connection strings.

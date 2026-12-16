# CashFlow IQ — GitHub Inclusion / Exclusion Report

## Safe to publish

- Root `README.md`
- `.gitignore`
- `requirements.txt`
- `.env.example`
- SQL scripts
- Python scripts
- Sanitized analytical outputs and validation summaries
- Project documentation
- MIT license
- Interview and portfolio package documentation

## Private/local-only

- `02_Source_Data`
- `04_Cleaned_Data`
- Raw source datasets
- Any source data containing confidential or unauthorized records
- PBIX/PDF artifacts containing embedded data
- Database dumps
- Credentials and connection strings

The current `.gitignore` excludes raw source datasets and PBIX/PDF artifacts.

## Local-only

- `.venv`
- `venv`
- `__pycache__`
- `*.pyc`
- `.env`
- editor-local settings
- Power BI local settings
- logs and temporary files

## CSV policy

Do not ignore every CSV. The following CSV classes are portfolio evidence:

- Phase 8.2 validation outputs.
- Phase 8.3 validation outputs.
- AR qualified and restricted datasets.
- AR exception and queue datasets.
- AP summary datasets.
- Dataset and KPI registers.

## Publication conditions

Before public publication:

1. Review the Git status before the first commit.
2. Confirm no private source data or report artifact is staged.
3. Confirm no credentials or connection strings are staged.
4. Confirm Power BI interaction testing if report behavior is being documented.

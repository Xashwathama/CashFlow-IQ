# CashFlow IQ — Python EDA Guide

## Primary phase scripts

The reproducible Phase 8 workflow is:

1. `01_scripts/Phase_8_2_Preparation.py`
2. `01_scripts/Phase_8_3_Analysis.py`
3. `01_scripts/Phase_8_3_AR_Independent_QA.py`

## Execution order

```powershell
python .\05_Python_EDA\01_scripts\Phase_8_2_Preparation.py
python .\05_Python_EDA\01_scripts\Phase_8_3_Analysis.py
python .\05_Python_EDA\01_scripts\Phase_8_3_AR_Independent_QA.py
```

## Inputs and outputs

- Phase 8.2 reads `03_phase_8_input`.
- Phase 8.2 writes `05_phase_8_2_outputs`.
- Phase 8.3 reads `05_phase_8_2_outputs`.
- Phase 8.3 writes `06_phase_8_3_outputs`.
- Independent QA reads the Phase 8.2 reconciliation output and writes QA files into `06_phase_8_3_outputs`.

## Required evidence

Preserve:

- `05_phase_8_2_outputs`
- `06_phase_8_3_outputs`
- AR qualified records.
- AR restricted records.
- AR exception records.
- Validation reports.
- Dataset registers.
- Run summaries.

## Legacy scripts

Older scripts are retained or archived only after dependency review. Do not delete a legacy script solely because a newer phase script exists.

## Path and credential rules

- Primary Phase 8 scripts resolve paths relative to their own locations.
- Database scripts prompt for credentials or read MySQL environment variables.
- Do not put real credentials in source files.
- Do not overwrite source evidence.

# CashFlow IQ — GitHub-Ready Change Log

## 2026-12-15

### Created

- `LICENSE`
- `.env.example`
- `01_SQL/README.md`
- `05_Python_EDA/README.md`
- `02_Source_Data/README.md`
- `03_Data_Quality/README.md`
- `04_Cleaned_Data/README.md`
- `08_Portfolio_Package/05_Project_Summary/GITHUB_INCLUSION_EXCLUSION_REPORT.md`
- `08_Portfolio_Package/05_Project_Summary/FINAL_HANDOFF.md`

### Updated

- `README.md`
  - Added the MIT license, final structure, and public/private data guidance.
- `requirements.txt`
  - Pinned package versions from the working environment.
- `.gitignore`
  - Excluded private source data, report artifacts, local environments, caches, and local settings.
- `06_PowerBI/README.md`
  - Removed the exact backup/PBIP references.
- `08_Portfolio_Package/04_Validation_Evidence/FINAL_PROJECT_QA_RUN.py`
  - Updated required-file and cleanup checks.
- `08_Portfolio_Package/04_Validation_Evidence/FINAL_PROJECT_QA_REPORT.md`
  - Updated the final GitHub-ready QA summary.
- Five Python scripts
  - Replaced the duplicate `02_data/extracted` path with `02_Loaded_Data`.

### Removed

- `.venv`
- `.vscode`
- `07_Archive`
- `08_Portfolio_Package/07_Cleanup_Records`
- `08_Portfolio_Package/03_Screenshots`
- `05_Python_EDA/03_outputs`
- `05_Python_EDA/04_outputs`
- `05_Python_EDA/05_KPI_Foundation`
- `05_Python_EDA/02_data`
- `06_PowerBI/pbip`
- `06_PowerBI/CashFlow_IQ_Backup.pbix`
- `06_PowerBI/P1 #48BC66.txt`
- Old generated inventory and duplicate reports
- Old project audit and license decision documents

### Preserved

- Final PBIX and final PDF.
- 21 SQL scripts.
- Primary Python scripts.
- Phase 8.2 and 8.3 outputs.
- AR qualified, restricted, exception, and validation evidence.
- Portfolio documentation.
- Private source and cleaned data folders.

### Validation

- Automated QA: 87 PASS, 0 FAIL, 1 REVIEW.
- Python syntax: PASS.
- CSV benchmark reconciliation: PASS.
- PBIX page metadata: PASS.
- Credential scan: PASS.
- No unexplained empty folders: PASS.

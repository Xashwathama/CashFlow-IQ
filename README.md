# CashFlow IQ

**Cash Flow & Working Capital Intelligence**

An evidence-first Data Analytics portfolio project for a fictional manufacturing company. CashFlow IQ uses MySQL, SQL, Python/Pandas, Excel/CSV, and Power BI to analyze accounts receivable, accounts payable, exceptions, and financial-evidence limitations.

> This repository does not claim certified DSO, DPO, DIO, Cash Conversion Cycle, Operating Cash Flow, or bank-certified cash receipts/payments.

## Project overview

CashFlow IQ demonstrates an end-to-end analytical workflow:

1. Load and inspect source data.
2. Clean and validate source datasets.
3. Create MySQL reporting and analytical views.
4. Reconcile AR populations.
5. Preserve restricted AR records.
6. Apply a fixed reporting cutoff.
7. Generate Phase 8.2 and Phase 8.3 evidence outputs.
8. Build a Power BI semantic model and report.
9. Document every unsupported financial KPI.

## Business problem

The fictional company needs a consistent view of:

- Qualified AR records.
- Positive-open and overdue invoices.
- Collection-priority queues.
- Customer-level invoice counts.
- AP invoice status by currency.
- Data-quality exceptions.
- Financial evidence eligibility.

The project deliberately separates supported count-based operational analysis from financial metrics that cannot be certified.

## Objectives

- Reconcile 30,965 AR source records.
- Preserve 24,344 restricted AR records.
- Use only 6,621 qualified records for date-dependent analysis.
- Calculate aging and overdue status at 2026-06-30.
- Create a count-based P1-P4 collection priority.
- Analyze AP invoice status without cross-currency aggregation.
- Keep exception and validation evidence visible.
- Build a professional Power BI report.

## Technology stack

- MySQL
- SQL
- Python
- Pandas
- Excel / CSV
- Power BI
- DAX

## Architecture

```mermaid
flowchart LR
    A[Source CSV / XLSX] --> B[MySQL Database]
    B --> C[SQL Cleaning and Validation]
    C --> D[Clean Reporting Views]
    D --> E[Final Analytical Views]
    E --> F[Python / Pandas]
    F --> G[Phase 8.2 / 8.3 Outputs]
    G --> H[Power BI Semantic Model]
    H --> I[DAX Measures and Report]
    J[Phase 7.5 Evidence Register] --> I
```

## Workflow

1. Run the numbered SQL scripts in `01_SQL` only when the MySQL database is available.
2. Inspect and profile source data.
3. Create clean and analytical views.
4. Run Phase 8.2 preparation.
5. Run Phase 8.3 final AR analysis.
6. Review validation reports.
7. Open the final PBIX in Power BI Desktop.
8. Review source paths and refresh configuration.

## Key results

### AR

| Metric | Result |
|---|---:|
| AR source records | 30,965 |
| Qualified AR records | 6,621 |
| Restricted AR records | 24,344 |
| Positive-open invoices | 1,393 |
| Overdue invoices | 950 |
| P1 collection queue | 582 |
| Qualified customers | 300 |
| Customers with positive open AR | 295 |
| Qualified exception records | 124 |

### AR aging distribution

Reporting cutoff: **2026-06-30**

| Bucket | Invoice count |
|---|---:|
| NOT DUE | 443 |
| 01-30 DAYS | 191 |
| 31-60 DAYS | 126 |
| 61-90 DAYS | 51 |
| 90+ DAYS | 582 |
| Total | 1,393 |

### AP invoice status

| Metric | Result |
|---|---:|
| AP invoices | 800 |
| Paid | 257 |
| Open | 267 |
| Partial | 276 |
| Paid invoice rate | 32.13% |
| Late invoice rate | 0.00% |
| Gross AP face value | 2,087,522.29 |

AP values are kept by currency. Different currencies are not converted or consolidated.

## Dashboard screenshots

The final dashboard screenshots require manual capture from Power BI Desktop. They are not generated in this repository.

The report contains:

- 01 - AP Intelligence
- 02 - AR Overview
- 03 - Collection Priority
- 04 - Customer Intelligence
- 05 - Data Quality & Exceptions
- 06 - Validation & Certification
- Three hidden tooltip pages
- Two hidden drill-through pages

## Analytical visualization example

![AR aging chart](./05_Python_EDA/03_phase_8_input/charts/01_ar_aging.png)

This is an existing analytical chart, not a Power BI dashboard screenshot.

## Repository structure

```text
CashFlow-IQ/
├── 01_SQL/
├── 02_Source_Data/
├── 03_Data_Quality/
├── 04_Cleaned_Data/
├── 05_Python_EDA/
├── 06_PowerBI/
├── 08_Portfolio_Package/
│   ├── 02_Documentation/
│   ├── 04_Validation_Evidence/
│   ├── 05_Project_Summary/
│   └── 06_Interview_Preparation/
├── .env.example
├── .gitignore
├── LICENSE
├── README.md
└── requirements.txt
```

## How to reproduce the analysis

### 1. Create a Python environment

```powershell
python -m venv .venv
.\.venv\Scripts\Activate.ps1
python -m pip install -r requirements.txt
```

### 2. Run the Phase 8.2 preparation

```powershell
python .\05_Python_EDA\01_scripts\Phase_8_2_Preparation.py
```

This reads `05_Python_EDA/03_phase_8_input` and writes `05_Python_EDA/05_phase_8_2_outputs`.

### 3. Run the Phase 8.3 final analysis

```powershell
python .\05_Python_EDA\01_scripts\Phase_8_3_Analysis.py
```

This reads Phase 8.2 outputs and writes `05_Python_EDA/06_phase_8_3_outputs`.

### 4. Run independent AR QA

```powershell
python .\05_Python_EDA\01_scripts\Phase_8_3_AR_Independent_QA.py
```

Review the Phase 8.3 validation report before using the outputs.

## Required dependencies

`requirements.txt` contains:

- pandas
- numpy
- matplotlib
- seaborn
- SQLAlchemy
- PyMySQL
- openpyxl

Versions are not pinned in the current requirements file.

## Database setup

The MySQL scripts are numbered in `01_SQL`. The database name used by the Python connection scripts is `cashflow_iq`.

The connection scripts prompt for MySQL username and password. Do not put real credentials in source files.

Run SQL scripts only when the database and source imports are available. Do not rerun destructive or import scripts automatically.

## Python execution instructions

The Phase 8.2 and Phase 8.3 scripts resolve input and output folders relative to their own locations.

Before rerunning:

- Confirm required input CSV files exist.
- Review existing output files.
- Do not overwrite source evidence.
- Compare row counts and validation results with the existing benchmarks.

## Power BI setup

Open:

```text
06_PowerBI/CashFlow-IQ_Final.pbix
```

Before refreshing:

1. Open the report in Power BI Desktop.
2. Review source paths.
3. Confirm the Phase 8.2 and Phase 8.3 CSV paths.
4. Refresh and compare row counts.
5. Review privacy and credential prompts.

The PBIP project contains machine-specific source paths and requires manual review.

## Data governance and limitations

### Evidence restrictions

- Bank statements: 150 records, zero certified external movements.
- Financial adjustments: 100 records, cash nature not established.
- Payment ledger: 300 records, zero settlement-certified.
- Sales invoices: accrual evidence only.
- Vendor bills: accrual evidence only.
- AP supplementary: invoice-status reporting, not actual outstanding liability.

### Blocked KPIs

- DSO
- DPO
- DIO
- Cash Conversion Cycle
- Operating Cash Flow
- Verified cash receipts
- Verified cash payments
- Customer monetary concentration

### AR restrictions

- Only qualified AR records are eligible for date-dependent aging.
- Restricted AR records must be retained.
- Positive-open and overdue populations are distinct metrics.

### Currency restriction

Do not convert or consolidate currencies.

## Reporting cutoff

The fixed reporting cutoff is **2026-06-30**.

## License

No public license is currently published. License and redistribution approval remain owner decisions. Private source data and report artifacts are excluded and are not covered by this repository.

## Disclaimer

This project uses fictional company data. It is a portfolio demonstration of analytics, validation, and evidence governance. It does not establish real-world company performance or financial problems.

For detailed evidence and methodology, see:

- [Project Overview](./08_Portfolio_Package/02_Documentation/01_Project_Overview.md)
- [Technical Architecture](./08_Portfolio_Package/02_Documentation/02_Technical_Architecture.md)
- [Data Dictionary](./08_Portfolio_Package/02_Documentation/03_Data_Dictionary.md)
- [Analytical Methodology](./08_Portfolio_Package/02_Documentation/04_Analytical_Methodology.md)
- [Data Quality and Validation](./08_Portfolio_Package/02_Documentation/05_Data_Quality_and_Validation.md)
- [Power BI User Guide](./08_Portfolio_Package/02_Documentation/06_PowerBI_User_Guide.md)

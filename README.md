# CashFlow IQ

**Cash Flow & Working Capital Intelligence**

An evidence-first Data Analytics portfolio project for a fictional manufacturing company, built with MySQL, SQL, Python/Pandas and Power BI.

> This project does not claim certified DSO, DPO, DIO, Cash Conversion Cycle, Operating Cash Flow, or bank-certified cash receipts/payments.

## Project workflow

1. Source profiling, cleaning and validation.
2. MySQL reporting and analytical views.
3. AR reconciliation and qualification.
4. Fixed-cutoff aging and collection prioritization.
5. AP invoice-status analysis.
6. Evidence governance and KPI eligibility controls.
7. Python/Pandas analytical outputs.
8. Power BI semantic model and report.

## Technology

- MySQL and SQL
- Python and Pandas
- Excel / CSV
- Power BI and DAX

## Validated results

### Accounts receivable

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

### AR aging — reporting cutoff 2026-06-30

| Bucket | Invoice count |
|---|---:|
| NOT DUE | 443 |
| 01-30 DAYS | 191 |
| 31-60 DAYS | 126 |
| 61-90 DAYS | 51 |
| 90+ DAYS | 582 |
| **Total** | **1,393** |

### Accounts payable

| Metric | Result |
|---|---:|
| AP invoices | 800 |
| Paid | 257 |
| Open | 267 |
| Partial | 276 |
| Paid invoice rate | 32.13% |
| Late invoice rate | 0.00% |
| Gross AP face value | 2,087,522.29 |

AP values remain separated by currency; no unsupported conversion or consolidation is performed.

## Power BI report

Six visible pages: AP Intelligence, AR Overview, Collection Priority, Customer Intelligence, Data Quality & Exceptions, and Validation & Certification. The report also contains three hidden tooltip pages and two hidden drill-through pages.

The intended final filename is 06_PowerBI/CashFlow-IQ_Final.pbix. **The PBIX is not currently committed to this public repository**; it remains an author-side artifact. Open it with Power BI Desktop after obtaining the file from the project owner. A PBIX can contain embedded model data, not just report visuals.

## Repository contents

- 01_SQL/ — database scripts and views
- 05_Python_EDA/ — analysis scripts, approved aggregate outputs and validation evidence
- 06_PowerBI/ — report documentation and project materials
- 08_Portfolio_Package/ — methodology, architecture, validation and interview documentation

Source datasets, cleaned source data and sensitive row-level exception exports are intentionally not published. Local 02_Source_Data and 04_Cleaned_Data folders are not part of this public repository.

## Reproduce the Python analysis

Create a virtual environment, install requirements.txt, then run the following scripts in order:

1. 05_Python_EDA/01_scripts/Phase_8_2_Preparation.py
2. 05_Python_EDA/01_scripts/Phase_8_3_Analysis.py
3. 05_Python_EDA/01_scripts/Phase_8_3_AR_Independent_QA.py

The scripts require corresponding local input datasets, which are intentionally excluded from the public repository. Do not commit raw or row-level operational exports when reproducing the workflow.

## Data governance and limitations

- Only qualified AR records are used for date-dependent aging.
- Restricted AR records are retained locally and excluded from public row-level exports.
- Operational payment applications are not independently bank-certified cash receipts.
- Bank-statement movements are not certified as external cash movements.
- Financial-adjustment cash nature is not established.
- AP partial gross values are not actual outstanding liabilities.
- DSO, DPO, DIO, CCC and Operating Cash Flow remain blocked.
- Monetary customer concentration is not published.
- Different currencies are not converted or consolidated.

## License

This repository includes the MIT License in LICENSE. It applies to repository content owned by the project author; it does not grant rights to third-party datasets, trademarks, or separately licensed materials. Source data and row-level operational exports are not included.

## Disclaimer

CashFlow IQ uses fictional company data. It is a portfolio demonstration of analytics, validation and evidence governance, not a representation of a real company's financial performance.

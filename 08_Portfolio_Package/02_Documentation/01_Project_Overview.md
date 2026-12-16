# CashFlow IQ — Project Overview

## Project summary

CashFlow IQ is an end-to-end Data Analytics portfolio project for a fictional manufacturing company. It combines MySQL, SQL, Python/Pandas, Excel/CSV data, and Power BI to analyze accounts receivable (AR), accounts payable (AP), data quality, exceptions, and financial-evidence limitations.

The project is designed to demonstrate evidence-based analytics rather than unsupported financial conclusions. Where source evidence is insufficient, the project blocks the KPI and documents the restriction.

## Business problem

The fictional company needs a consistent view of:

- Qualified AR records and positive-open invoices.
- Overdue invoice prioritization.
- Customer-level invoice counts.
- AP invoice status by currency.
- Exceptions and restricted AR records.
- The evidence required for financial KPIs.

The project separates supported count-based operational analysis from financial metrics that cannot be certified from the available evidence.

## Objectives

- Reconcile the AR source population and preserve restricted records.
- Qualify only records with complete date evidence for date-dependent analysis.
- Calculate aging and overdue status at a fixed reporting cutoff.
- Prioritize overdue invoices using P1-P4 count-based rules.
- Analyze AP invoice status and gross face value without cross-currency consolidation.
- Retain exception and data-quality evidence.
- Build an interactive Power BI report with drill-through and tooltip pages.
- Document every material financial-evidence limitation.

## Fictional company context

The project uses fictional manufacturing-company data. It does not establish real-world financial problems or real-world company performance.

## Technology stack

- MySQL
- SQL
- Python
- Pandas
- Excel / CSV
- Power BI
- DAX

## Data sources

The workspace contains source data for:

- VISTA AR: customers, invoices, payments, payment applications, collection activity, disputes, and date dimension.
- Financial Ledger: accounts, bank statements, financial adjustments, payments, sales invoices, and vendor bills.
- AP Supplementary: invoice-status data.

Raw source datasets are private/local by default and require owner approval before publication.

## Workflow

1. Load and inspect source data.
2. Clean and profile datasets.
3. Reconcile source records with SQL and Python.
4. Create clean reporting views and final analytical views.
5. Apply Phase 7.5 financial-evidence certification.
6. Prepare Phase 8.2 AR and AP outputs.
7. Run Phase 8.3 AR aging, overdue, priority, customer, and exception analysis.
8. Validate outputs against expected benchmarks.
9. Build the Power BI model and report.
10. Document limitations and create a portfolio package.

## Verified analytical results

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

Reporting cutoff: **2026-06-30**.

### AR aging

| Bucket | Invoice count |
|---|---:|
| NOT DUE | 443 |
| 01-30 DAYS | 191 |
| 31-60 DAYS | 126 |
| 61-90 DAYS | 51 |
| 90+ DAYS | 582 |
| Total | 1,393 |

### AP

| Metric | Result |
|---|---:|
| AP invoices | 800 |
| Paid | 257 |
| Open | 267 |
| Partial | 276 |
| Paid invoice rate | 32.13% |
| Late invoice rate | 0.00% |
| Gross AP face value | 2,087,522.29 |

AP values are reported by currency. Different currencies are not converted or consolidated.

## Dashboard pages

The final PBIX contains six visible report pages:

1. AP Intelligence
2. AR Overview
3. Collection Priority
4. Customer Intelligence
5. Data Quality & Exceptions
6. Validation & Certification

It also contains three hidden tooltip pages and two hidden drill-through pages.

## Key limitations

- DSO, DPO, DIO, Cash Conversion Cycle, and Operating Cash Flow are blocked.
- Bank statements contain 150 records with zero certified external movements.
- Financial adjustments contain 100 records and cash nature is not established.
- Payment ledger contains 300 records and is not settlement-certified.
- Sales invoices and vendor bills are accrual evidence only.
- AP supplementary data is certified for invoice-status reporting, not actual outstanding liability.
- Operational payment applications are not independently bank-certified cash receipts.
- Customer monetary concentration has not been calculated.
- Currency values have not been converted or consolidated.
- Only qualified AR records are eligible for date-dependent aging and collection analysis.

## Conclusion

CashFlow IQ demonstrates a controlled analytics workflow with explicit evidence boundaries. It provides supported AR/AP operational analysis and a professional Power BI reporting layer while preventing unsupported financial conclusions.

# CashFlow IQ — Interview Guide

## 60-second explanation

CashFlow IQ is an end-to-end analytics project for a fictional manufacturing company. I used SQL and Python/Pandas to reconcile AR and AP source data, preserve restricted records, create qualified AR outputs, and validate the results. I then built a Power BI report with AP, AR, collection-priority, customer, data-quality, and validation pages. The key design choice is evidence-first analytics: unsupported metrics are blocked instead of invented.

## 3-minute technical explanation

The project starts with source CSV/XLSX data for VISTA AR, the Financial Ledger, and AP Supplementary. SQL scripts create and validate the database and reporting views. Python/Pandas performs date parsing, numeric conversion, AR qualification, and Phase 8.2/8.3 analysis.

The AR source contains 30,965 records. Only 6,621 records are marked `QUALIFIED`, and the 24,344 restricted records are preserved. The qualified population is used for date-dependent analysis at a fixed cutoff of 2026-06-30. It produces 1,393 positive-open invoices, 950 overdue invoices, and a 582-invoice P1 queue.

The project also contains AP status summaries. The AP population has 800 invoices: 257 paid, 267 open, and 276 partial. Values are kept by currency and are not converted or consolidated.

The Power BI report contains six visible pages plus tooltip and drill-through pages. The model uses a qualified AR fact table, qualified customer and date dimensions, restricted records, exception records, and supporting summaries.

The project does not certify DSO, DPO, DIO, CCC, Operating Cash Flow, or bank-certified cash receipts. Those restrictions are documented in the Phase 7.5 evidence register.

## Business problem and solution

The business problem is to separate supported operational analysis from unsupported financial claims. The solution is a controlled workflow that preserves source evidence, qualifies only eligible AR records, applies a fixed cutoff, validates populations, and makes restrictions visible in the report.

## SQL questions

### What SQL work did you perform?

- Database setup and source validation.
- Clean reporting views.
- Final analytical views.
- Financial Ledger validation.
- Phase 7.5 evidence and KPI eligibility registers.

### How did you preserve restricted records?

The Phase 8.2 workflow separates `QUALIFIED` records from all non-qualified records. The restricted dataset remains available for data-quality and exception analysis.

### Why did you block financial KPIs?

The available bank, adjustment, and payment evidence did not establish certified cash movements or settlement. The SQL evidence register explicitly blocks unsupported KPIs.

## Python/Pandas questions

### How did you calculate AR aging?

I calculated `days_past_due = reporting_cutoff - due_date_parsed`, then assigned the verified bucket ranges.

### How did you qualify AR records?

I normalized `ar_qualification` by trimming and converting to uppercase, then selected only `QUALIFIED`.

### How did you validate the results?

I created explicit validation checks for row counts, unique IDs, date completeness, aging reconciliation, customer and date dimensions, foreign-key coverage, collection queue coverage, and balance profile reconciliation.

## Power BI/DAX questions

### Which DAX measures did you implement?

The model includes measures for qualified AR invoices, positive-open invoices, overdue invoices, P1 critical invoices, qualified customers, customers with positive open AR, overdue customer count, average days past due, aging bucket counts, overdue rate, and P1 share.

### How did you handle the reporting cutoff?

The Phase 8.3 fact table contains a fixed reporting cutoff and precomputed days past due and aging bucket fields. The report uses those fields for count-based AR analysis.

### What is not tested?

The report's visual interactions and refresh behavior have not been tested through Power BI Desktop in this preparation. Those actions require manual verification.

## Data-quality questions

### What is the difference between qualified and restricted AR?

Qualified records are eligible for date-dependent aging and collection analysis. Restricted records are retained for data-quality and exception analysis but are not used for qualified date-dependent analysis.

### What is the difference between positive-open and overdue?

Positive-open is a balance classification. Overdue is a date-dependent subset of positive-open invoices whose days past due is greater than zero.

### What did Phase 8.3 validate?

It validated 17 checks, including population counts, aging reconciliation, customer uniqueness, date dimension uniqueness, foreign-key coverage, queue matching, date completeness, and balance profile reconciliation.

## Financial-evidence questions

### Why is DSO not certified?

The required AR balance and aligned revenue denominator are not sufficiently validated for a certified DSO KPI.

### Why is AP partial gross value not actual outstanding liability?

The AP supplementary data does not provide the required paid amount or remaining balance evidence.

### Why are payment applications not cash receipts?

Operational payment records are not independently matched to bank settlement evidence.

## Challenges and solutions

- **Challenge:** A large source population contained records not eligible for date-dependent analysis.  
  **Solution:** Separate qualified and restricted populations and preserve the restricted dataset.

- **Challenge:** Multiple metrics could appear to be cash KPIs when evidence was insufficient.  
  **Solution:** Add a Phase 7.5 evidence register and block unsupported metrics.

- **Challenge:** Currency values could be accidentally consolidated.  
  **Solution:** Keep AP summaries by currency and document the restriction.

- **Challenge:** The report has a complex page and model structure.  
  **Solution:** Inspect the final PBIX archive and document the six visible pages, three tooltips, and two drill-through pages.

## Honest limitations

- No real-world financial conclusion is claimed.
- No currency conversion is performed.
- No customer monetary concentration is calculated.
- No Power BI visual interaction test is claimed.
- No MySQL execution is claimed unless the database is available and the scripts are run.
- Raw source data requires permission before publication.

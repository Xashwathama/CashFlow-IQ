# CashFlow IQ — Power BI Report

## Final report

The private final PBIX and PDF exports are owner-only artifacts and are not published. The public repository documents the report structure and approved evidence.

The private final PBIX was inspected as an archive for report metadata:

- Six visible report pages.
- Three hidden tooltip pages.
- Two hidden drill-through pages.

## Report pages

### Visible pages

1. `01 - AP Intelligence`
2. `02 - AR Overview`
3. `03 - Collection Priority`
4. `04 - Customer Intelligence`
5. `05 - Data Quality & Exceptions`
6. `06 - Validation & Certification`

### Hidden tooltip pages

- `TT - AR Aging`
- `TT - Collection Priority`
- `TT - Customer Intelligence`

### Hidden drill-through pages

- `DT - Customer Details`
- `DT - Invoice Details`

## Required data sources

The report uses Phase 8.2 and Phase 8.3 analytical CSV outputs, including:

- `FactAR_Qualified_PowerBI.csv`
- `DimCustomer_Qualified.csv`
- `DimDate.csv`
- `AR_restricted_records.csv`
- `AR_qualified_exception_register.csv`
- AP and collection summary datasets

The extracted PBIP project is not retained in the GitHub-ready workspace because it contains machine-specific source paths.

## Refresh configuration

Before refreshing:

1. Open the PBIX in Power BI Desktop.
2. Review data source settings.
3. Confirm the current Phase 8.2 and Phase 8.3 CSV paths.
4. Refresh the model.
5. Compare row counts with the validation reports.
6. Review privacy and credential prompts.

Do not claim refresh success unless it was performed in Power BI Desktop.

## Reporting cutoff

The fixed reporting cutoff is **2026-06-30**.

## Model and DAX

The semantic model includes qualified AR fact data, qualified customer and date dimensions, restricted records, exception records, supporting AP summaries, and measures for:

- Qualified AR invoices.
- Positive-open invoices.
- Qualified overdue invoices.
- P1 critical invoices.
- Qualified customers.
- Customers with positive open AR.
- Customers with overdue invoices.
- Average days past due.
- Aging bucket counts.
- Overdue rate and P1 share.

## Known limitations

- DSO, DPO, DIO, Cash Conversion Cycle, and Operating Cash Flow are blocked.
- Operational payment applications are not independently bank-certified cash receipts.
- AP partial gross values are not actual outstanding liabilities.
- Different currencies are not converted or consolidated.
- Customer monetary concentration is not calculated.
- Visual interactions have not been tested in Power BI Desktop.
- The extracted PBIP project was removed because its source paths were machine-specific.

## Private report artifacts

The author-maintained PBIX and PDF exports are kept outside the public repository:

- `CashFlow-IQ_Final.pbix` — private authoring artifact
- `CashFlow-IQ_Final.pdf` — private export artifact

Do not overwrite or redistribute these files without owner approval.

## PDF export

`06_PowerBI/CashFlow-IQ_Final.pdf` exists. Its valid PDF header and size were inspected, but page count and visual equivalence require manual review.

To export the final report manually:

1. Open `CashFlow-IQ_Final.pbix` in Power BI Desktop.
2. Confirm the report pages and interactions.
3. Export to PDF.
4. Review page count, page order, and visual content.
5. Save the approved PDF in the portfolio package only after owner approval.

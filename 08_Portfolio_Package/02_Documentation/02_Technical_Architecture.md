# CashFlow IQ — Technical Architecture

## Architecture

```mermaid
flowchart LR
    A[Source CSV / XLSX] --> B[MySQL Database]
    B --> C[SQL Cleaning and Validation]
    C --> D[Clean Reporting Views]
    D --> E[Final Analytical Views]
    E --> F[Python / Pandas Processing]
    F --> G[Phase 8.2 and 8.3 CSV Outputs]
    G --> H[Power BI Semantic Model]
    H --> I[DAX Measures and Report Pages]
    J[Phase 7.5 Evidence Register] --> I
    K[Validation Reports] --> I
```

## Source data

The source layer contains:

- VISTA AR datasets.
- Financial Ledger datasets.
- AP Supplementary data.
- Excel data dictionaries and inspection files.

The source datasets are retained in `02_Source_Data`.

## MySQL database

The SQL scripts create and validate the database, cleaning logic, reporting views, analytical views, and financial-evidence register.

The numbered scripts in `01_SQL` cover:

- Database creation and loading.
- Source validation.
- Clean reporting views.
- Final analytical views.
- Financial Ledger validation.
- Phase 3 and Phase 6 transformations.
- Phase 7 evidence certification.

The SQL scripts are not rerun automatically by this portfolio preparation.

## SQL transformations and views

SQL is used to:

- Reconcile source populations.
- Validate identifiers and dates.
- Create clean reporting views.
- Create final analytical views.
- Validate Financial Ledger views.
- Establish Phase 7.5 evidence eligibility.

The Phase 7.5 evidence register is the controlling restriction layer for financial KPIs.

## Python processing

Python scripts in `05_Python_EDA` perform:

- Database connection and loading.
- Data profiling.
- Date and financial validation.
- Deeper EDA.
- Monthly trends and correlation analysis.
- Concentration-risk review.
- Phase 8.2 preparation.
- Phase 8.3 final AR analysis.
- Independent AR QA.

The scripts preserve analytical logic and expected outputs.

## Pandas workflows

Pandas is used to:

- Parse dates.
- Normalize qualification labels.
- Convert numeric fields.
- Reconcile invoice-level populations.
- Calculate positive-open and overdue populations.
- Create aging buckets.
- Create collection priority and customer priority counts.
- Generate validation reports and dataset registers.

## Analytical output datasets

The main evidence outputs are:

- `05_Python_EDA/05_phase_8_2_outputs`
- `05_Python_EDA/06_phase_8_3_outputs`

The Phase 8.2 outputs preserve qualified and restricted AR populations and AP summaries. The Phase 8.3 outputs contain the final AR fact, customer dimension, date dimension, aging summary, collection queue, exception register, and validation reports.

## Power BI model

The PBIP semantic model contains:

- `FactAR_Qualified`
- `DimCustomer_Qualified`
- `DimDate_Qualified`
- `AR_restricted_records`
- `AR_Exceptions`
- Supporting AP and collection summary tables
- Measures and validation tables

The model uses a due-date relationship for qualified AR aging and an inactive invoice-date relationship for alternate date analysis.

## DAX and report layer

The DAX layer includes measures for:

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

The report layer contains six visible pages, three tooltip pages, and two drill-through pages.

## Validation and evidence flow

```mermaid
flowchart TD
    A[Source reconciliation] --> B[Phase 8.2 preparation]
    B --> C[Phase 8.2 validation]
    C --> D[Phase 8.3 AR analysis]
    D --> E[Phase 8.3 independent QA]
    E --> F[17-check validation report]
    G[Phase 7.5 evidence register] --> H[KPI eligibility register]
    H --> I[Power BI restrictions]
    F --> I
```

The validation flow is evidence-first. A passing validation confirms the tested population and logic; it does not override a Phase 7.5 evidence restriction.

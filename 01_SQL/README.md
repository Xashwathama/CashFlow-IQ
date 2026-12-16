# CashFlow IQ — SQL Execution Guide

## Execution order

Run the numbered SQL scripts in the order shown below. Do not execute destructive scripts automatically.

### 01 — Setup

1. `01_Setup/1_Create.sql`
2. `01_Setup/2_.sql`

### 02 — Data quality

3. `02_Data_Quality/3_Phase-4_Validation-1.sql`
4. `02_Data_Quality/4_Validation-2.sql`
5. `02_Data_Quality/5_Validation-3.sql`
6. `02_Data_Quality/6_Validation-4.sql`
7. `02_Data_Quality/7_Validation-5.sql`
8. `02_Data_Quality/8_Validation-6.sql`
9. `02_Data_Quality/9_Cash&Bank_Statement_Validation-7.sql`
10. `02_Data_Quality/10_KPI_readiness_and_cross-table_reconciliation_Inspection-1.sql`
11. `02_Data_Quality/11_Inspection-2.sql`

### 03 — Transformations

12. `03_Transformations/12_Create_clean_reporting_views.sql`
13. `03_Transformations/13_Create_final_analytical_views.sql`
14. `06_Validation/14_Validate_the_Financial_Ledger_views.sql`
15. `03_Transformations/15_Phase_3.1_to_Phase_3.3E.sql`
16. `03_Transformations/16_Phase_3.3G_to_PHASE_3.3I.sql`
17. `03_Transformations/17_Phase_3.4.sql`

### 04 — Analysis

17. `04_Analysis/18_Phase_6.2.sql`
18. `04_Analysis/19_Phase_6.3.sql`
19. `04_Analysis/20_Phase_6.4.sql`

### 05 — Financial evidence

20. `05_Financial_Evidence/21_Phase_7.sql`

### 06 — Validation

The Financial Ledger validation script is `14_Validate_the_Financial_Ledger_views.sql`.
It executes immediately after script 13 and before script 15.

## Evidence restrictions

The Phase 7.5 evidence register:

- Blocks DSO, DPO, DIO, Cash Conversion Cycle, and Operating Cash Flow.
- Marks bank statements as not certified for cash movement.
- Marks financial adjustments as cash-nature not established.
- Marks the payment ledger as not settlement-certified.
- Allows AP supplementary data only for invoice-status reporting.
- Allows sales invoices and vendor bills only as accrual evidence.

Do not modify completed certification logic for cosmetic cleanup.

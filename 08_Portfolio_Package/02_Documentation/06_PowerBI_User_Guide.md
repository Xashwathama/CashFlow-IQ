# CashFlow IQ — Power BI User Guide

## Opening the report

Open `06_PowerBI/CashFlow-IQ_Final.pbix` in Power BI Desktop.

The report contains six visible pages, three hidden tooltip pages, and two hidden drill-through pages.

## Visible report pages

### 01 - AP Intelligence

AP invoice-status and currency summary page.

Use it to review:

- AP invoice counts.
- Paid, open, and partial status.
- Gross invoice face value by currency.
- AP vendor and timing summaries.

Do not aggregate values across currencies.

### 02 - AR Overview

AR overview page for qualified AR populations.

Use it to review:

- Qualified AR invoice count.
- Positive-open invoices.
- Overdue invoices.
- Customer counts.
- Aging distribution.

### 03 - Collection Priority

Collection-priority page for overdue positive-open invoices.

Use it to review:

- P1-P4 collection priority.
- 90+ day overdue population.
- Collection queue.
- Count-based prioritization.

### 04 - Customer Intelligence

Customer-level count-based analysis.

Use it to review:

- Qualified customer count.
- Customers with positive open AR.
- Overdue invoice counts by customer.
- Customer priority.

This page does not calculate customer monetary concentration.

### 05 - Data Quality & Exceptions

Data-quality and exception page.

Use it to review:

- Restricted AR record count of 24,344.
- Qualified exception records.
- Validation and exception context.

### 06 - Validation & Certification

Evidence and KPI eligibility page.

Use it to review:

- Phase 7.5 evidence restrictions.
- Blocked KPIs.
- Reporting cutoff.
- Validation status.

## Tooltip pages

The final PBIX contains:

- TT - AR Aging
- TT - Collection Priority
- TT - Customer Intelligence

Hover over supported visuals to view the tooltip context. Tooltip behavior requires manual testing in Power BI Desktop.

## Drill-through pages

The final PBIX contains:

- DT - Customer Details
- DT - Invoice Details

Use the report's configured drill-through actions from supported customer or invoice visuals. Drill-through behavior requires manual testing.

## Reporting cutoff

The fixed reporting cutoff is **2026-06-30**. Date-dependent AR calculations use this cutoff.

## KPI interpretation

- Positive-open invoice count is 1,393.
- Overdue invoice count is 950.
- P1 collection queue is 582.
- The P1 queue is a count-based priority population, not a monetary risk score.
- Applied amounts are not independently bank-certified cash receipts.
- AP gross face value is not actual outstanding liability.
- DSO, DPO, DIO, CCC, and Operating Cash Flow are not certified.

## Slicers and visual interactions

Slicers and visual interactions should be tested in Power BI Desktop. This guide does not claim visual interaction testing has been completed.

## Refresh configuration

The PBIP TMDL source paths point to an older machine-specific location. Before refreshing:

1. Open the PBIX in Power BI Desktop.
2. Review data source settings.
3. Confirm the Phase 8.2 and Phase 8.3 CSV paths.
4. Refresh and compare row counts.
5. Review any privacy or credential prompts.

Do not publish the report until the source paths and refresh behavior are verified.

## Screenshot checklist

Capture only actual report screenshots after manual testing:

- AP Intelligence
- AR Overview
- Collection Priority
- Customer Intelligence
- Data Quality & Exceptions
- Validation & Certification
- AR Aging tooltip
- Collection Priority tooltip
- Customer Intelligence tooltip
- Customer Details drill-through
- Invoice Details drill-through

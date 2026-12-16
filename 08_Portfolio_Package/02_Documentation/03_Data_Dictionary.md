# CashFlow IQ — Data Dictionary

This dictionary documents the actual headers and inferred pandas data types in the Phase 8.2 and Phase 8.3 evidence outputs. It does not assign meanings that cannot be supported by the field name or source script.

## AR reconciliation and qualification

### `01_AR_invoice_reconciliation_typed.csv`

Rows: 30,965. Grain: one row per invoice.

| Field | Actual pandas type | Meaning / use | Restriction |
|---|---|---|---|
| `invoice_id` | string | Invoice identifier | Must be unique |
| `customer_id` | string | Customer identifier | Foreign-key candidate |
| `invoice_date` | string | Source invoice date text | Preserved source value |
| `due_date` | string | Source due date text | Preserved source value |
| `invoice_amount` | float64 | Source invoice amount | Numeric conversion is separate |
| `applied_amount` | float64 | Source applied amount | Not bank-certified cash |
| `open_balance` | float64 | Source open balance | Numeric conversion is separate |
| `ar_qualification` | string | Source qualification label | Normalized separately |
| `invoice_date_parsed` | string | Parsed date text | Date-dependent analysis only after qualification |
| `due_date_parsed` | string | Parsed date text | Date-dependent analysis only after qualification |
| `invoice_amount_numeric` | float64 | Numeric invoice amount | Used in analytical calculations |
| `applied_amount_numeric` | float64 | Numeric applied amount | Not settlement evidence |
| `open_balance_numeric` | float64 | Numeric open balance | Positive values classify as open |
| `ar_qualification_normalized` | string | Trimmed uppercase qualification | `QUALIFIED` selects the eligible population |

### `02_AR_qualification_profile.csv`

Rows: 5. Grain: one row per qualification category.

| Field | Actual pandas type | Meaning / use |
|---|---|---|
| `ar_qualification_normalized` | string | Qualification category |
| `invoice_count` | int64 | Row count |
| `distinct_invoice_count` | int64 | Distinct invoice IDs |

### `03_AR_qualified_only.csv`

Rows: 6,621. Same field schema as `01_AR_invoice_reconciliation_typed.csv`. It contains only `ar_qualification_normalized = QUALIFIED`.

### `04_AR_restricted_records.csv`

Rows: 24,344. Same field schema as `01_AR_invoice_reconciliation_typed.csv`. It contains all non-qualified records and must be retained for exception/data-quality analysis.

## AP summary datasets

### `21_AP_currency_status_summary.csv`

Rows: 15. Grain: currency + status.

| Field | Actual pandas type | Meaning / use | Restriction |
|---|---|---|---|
| `currency` | string | Currency label | Do not aggregate across currencies |
| `status_normalized` | string | Invoice status | OPEN, PAID, or PARTIAL |
| `invoice_count` | int64 | Invoice count | Summary grain |
| `gross_invoice_amount` | float64 | Gross invoice face value | Not outstanding liability |
| `average_invoice_amount` | float64 | Average gross invoice amount | Descriptive only |

### `22_AP_vendor_summary.csv`

Rows: 75. Grain: vendor + currency + status.

| Field | Actual pandas type | Meaning / use |
|---|---|---|
| `vendor` | string | Vendor label |
| `currency` | string | Currency label |
| `status_normalized` | string | Invoice status |
| `invoice_count` | int64 | Invoice count |
| `gross_invoice_amount` | float64 | Gross invoice face value |

### `23_AP_payment_timing_by_currency.csv`

Rows: 5. Grain: currency.

| Field | Actual pandas type | Meaning / use | Restriction |
|---|---|---|---|
| `currency` | string | Currency label | Do not aggregate |
| `paid_invoice_count` | int64 | Paid invoice count | Summary only |
| `average_days_to_payment` | float64 | Average days to payment | Descriptive timing |
| `median_days_to_payment` | float64 | Median days to payment | Descriptive timing |
| `average_days_vs_due_date` | float64 | Average days versus due date | Not DPO |
| `late_invoice_count` | int64 | Late invoice count | 0 in current output |

## Phase 8.3 AR outputs

### `01_AR_aging_count_summary.csv`

Rows: 5.

| Field | Actual pandas type | Meaning |
|---|---|---|
| `aging_bucket` | string | Aging category |
| `invoice_count` | int64 | Invoice count |
| `customer_count` | int64 | Customer count |
| `reporting_cutoff` | string | Fixed cutoff text |

### `02_AR_collection_priority_queue.csv`

Rows: 950. Grain: one row per overdue positive-open invoice.

| Field | Actual pandas type | Meaning / restriction |
|---|---|---|
| `invoice_id` | string | Invoice identifier |
| `customer_id` | string | Customer identifier |
| `invoice_date_parsed` | string | Parsed invoice date |
| `due_date_parsed` | string | Parsed due date |
| `days_past_due` | int64 | Reporting-cutoff minus due date |
| `aging_bucket` | string | Aging category |
| `aging_bucket_sort` | int64 | Aging sort order |
| `collection_priority` | string | P1-P4 count-based priority |
| `collection_priority_sort` | int64 | Priority sort order |
| `invoice_amount_numeric` | float64 | Numeric invoice amount |
| `applied_amount_numeric` | float64 | Applied amount; not bank-certified cash |
| `open_balance_numeric` | float64 | Positive-open balance |

### `03_AR_customer_priority_count_analysis.csv`

Rows: 295. Grain: one row per customer with positive open AR.

| Field | Actual pandas type | Meaning |
|---|---|---|
| `priority_rank` | int64 | Rank in customer priority output |
| `customer_id` | string | Customer identifier |
| `qualified_open_invoice_count` | int64 | Positive-open qualified invoice count |
| `overdue_invoice_count` | int64 | Overdue invoice count |
| `overdue_1_30_count` | int64 | 01-30 days overdue count |
| `overdue_31_60_count` | int64 | 31-60 days overdue count |
| `overdue_61_90_count` | int64 | 61-90 days overdue count |
| `overdue_90_plus_count` | int64 | 90+ days overdue count |
| `oldest_days_past_due` | int64 | Maximum days past due |
| `customer_priority` | string | Count-based customer priority |
| `customer_priority_sort` | int64 | Priority sort order |

### `05_DimCustomer_Qualified.csv`

Rows: 300. Grain: one row per qualified customer.

| Field | Actual pandas type | Meaning |
|---|---|---|
| `customer_id` | string | Customer identifier |
| `qualified_invoice_count` | int64 | Qualified invoice count |
| `open_invoice_count` | int64 | Positive-open invoice count |
| `overdue_invoice_count` | int64 | Overdue invoice count |

### `06_DimDate.csv`

Rows: 582. Grain: one row per date.

| Field | Actual pandas type | Meaning |
|---|---|---|
| `date` | string | Calendar date |
| `date_key` | int64 | YYYYMMDD date key |
| `year` | int64 | Year |
| `quarter` | string | Quarter label |
| `month_number` | int64 | Month number |
| `month_name` | string | Month name |
| `year_month` | string | Year-month label |
| `year_month_sort` | int64 | Sort key |
| `day` | int64 | Day of month |

### `08_AR_qualified_exception_register.csv`

Rows: 124. Grain: one row per qualified exception.

| Field | Actual pandas type | Meaning |
|---|---|---|
| `invoice_id` | string | Invoice identifier |
| `customer_id` | string | Customer identifier |
| `invoice_date_parsed` | string | Parsed invoice date |
| `due_date_parsed` | string | Parsed due date |
| `invoice_amount_numeric` | float64 | Numeric invoice amount |
| `applied_amount_numeric` | float64 | Numeric applied amount |
| `open_balance_numeric` | float64 | Numeric open balance |
| `exception_reason` | string | Exception reason |
| `exception_severity` | string | Exception severity |

### `11_FactAR_Qualified_PowerBI.csv`

Rows: 6,621. Grain: one row per qualified invoice.

| Field | Actual pandas type | Meaning / restriction |
|---|---|---|
| `invoice_id` | string | Invoice identifier |
| `customer_id` | string | Customer identifier |
| `invoice_date` | string | Source invoice date |
| `due_date` | string | Source due date |
| `invoice_amount` | float64 | Source invoice amount |
| `applied_amount` | float64 | Source applied amount |
| `open_balance` | float64 | Source open balance |
| `ar_qualification` | string | Source qualification |
| `invoice_date_parsed` | string | Parsed invoice date |
| `due_date_parsed` | string | Parsed due date |
| `invoice_amount_numeric` | float64 | Numeric invoice amount |
| `applied_amount_numeric` | float64 | Numeric applied amount; not bank-certified cash |
| `open_balance_numeric` | float64 | Numeric open balance |
| `ar_qualification_normalized` | string | Normalized qualification |
| `reporting_cutoff` | string | Fixed cutoff |
| `balance_position` | string | Positive, zero, negative, or missing balance |
| `invoice_month` | string | Invoice month label |
| `invoice_date_key` | int64 | Invoice date key |
| `due_date_key` | int64 | Due date key |
| `reporting_cutoff_key` | int64 | Cutoff date key |
| `days_past_due` | int64 | Cutoff minus due date |
| `aging_bucket` | string | Aging category |
| `aging_bucket_sort` | float64 | Aging sort order |
| `overdue_flag` | bool | Positive-open and days past due > 0 |
| `collection_priority` | string | P1-P4 or MONITOR |
| `collection_priority_sort` | float64 | Priority sort order |

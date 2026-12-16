# CashFlow IQ — Analytical Methodology

## Reporting cutoff

The fixed reporting cutoff is **2026-06-30**. All date-dependent AR calculations use this date.

## AR qualification

Phase 8.2 normalizes `ar_qualification` by trimming whitespace and converting to uppercase. Only rows with `ar_qualification_normalized = QUALIFIED` are retained in the qualified population.

The qualified population contains 6,621 rows. All non-qualified rows are retained in `AR_restricted_records` for exception and data-quality analysis.

## Positive-open balance classification

The Phase 8.3 script uses `open_balance_numeric`:

- `open_balance_numeric > 0` → `POSITIVE_OPEN`
- `open_balance_numeric = 0` → `ZERO_BALANCE`
- `open_balance_numeric < 0` → `NEGATIVE_BALANCE`
- Missing → `MISSING_BALANCE`

Only `POSITIVE_OPEN` rows are eligible for aging and overdue analysis.

## AR aging

For positive-open invoices:

```text
days_past_due = reporting_cutoff - due_date_parsed
```

The aging buckets are:

- `NOT DUE`: days past due <= 0
- `01-30 DAYS`: 1 to 30
- `31-60 DAYS`: 31 to 60
- `61-90 DAYS`: 61 to 90
- `90+ DAYS`: > 90

The positive-open population contains 1,393 invoices and reconciles to exactly one bucket.

## Overdue calculation

An invoice is overdue when:

```text
open_balance_numeric > 0
AND days_past_due > 0
```

The overdue population contains 950 invoices.

## Collection priority

The collection priority is count-based and not a monetary risk score:

| Aging bucket | Priority |
|---|---|
| 90+ DAYS | P1 |
| 61-90 DAYS | P2 |
| 31-60 DAYS | P3 |
| 01-30 DAYS | P4 |
| NOT DUE | MONITOR |

The P1 collection queue contains 582 invoices.

## Customer priority

Customer priority is derived from overdue invoice counts:

1. If the customer has any 90+ day overdue invoice, priority is P1.
2. Otherwise, any 61-90 day invoice → P2.
3. Otherwise, any 31-60 day invoice → P3.
4. Otherwise, any 01-30 day invoice → P4.
5. Otherwise → MONITOR.

The customer output is count-based. It does not calculate monetary concentration.

## AP invoice status analysis

The AP summary outputs are grouped by currency and normalized status:

- PAID
- OPEN
- PARTIAL

The current AP summary contains:

- 800 invoices.
- 257 paid.
- 267 open.
- 276 partial.
- 32.13% paid invoice rate.

Gross invoice face value is reported by currency. Partial gross values are not treated as actual outstanding liabilities.

## Exception analysis

The Phase 8.3 exception register contains 124 qualified records. Exception reasons and severity are preserved in the output. An anomaly flag does not automatically exclude a record.

## Financial evidence restrictions

Phase 7.5 establishes:

- Bank statements: 150 records, zero certified external movements.
- Financial adjustments: 100 records, cash nature not established.
- Payment ledger: 300 records, zero settlement-certified.
- Sales invoices: accrual evidence only.
- Vendor bills: accrual evidence only.
- AP supplementary: invoice-status reporting only.

The following metrics are blocked:

- DSO
- DPO
- DIO
- Cash Conversion Cycle
- Operating Cash Flow
- Cash receipts
- Cash payments
- Customer monetary concentration

## Restrictions

- Only qualified AR records are eligible for date-dependent analysis.
- Restricted AR records must be retained.
- No currency conversion or cross-currency aggregation is performed.
- Operational payment application amounts are not independently bank-certified cash receipts.
- Customer and invoice analysis remain at separate grains.

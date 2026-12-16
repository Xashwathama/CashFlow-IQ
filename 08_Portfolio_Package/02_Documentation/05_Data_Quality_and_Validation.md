# CashFlow IQ — Data Quality and Validation

## Phase 7.5 financial evidence certification

Phase 7.5 establishes the evidence boundaries for the project:

| Evidence area | Records | Certification decision |
|---|---:|---|
| AR invoice reconciliation | 30,965 | Qualified subset only |
| AP supplementary | 800 | Certified for invoice-status reporting |
| Sales invoices | 250 | Accrual evidence only |
| Vendor bills | 200 | Accrual evidence only |
| Payment ledger | 300 | Not certified as settlement evidence |
| Bank statements | 150 | Not certified for cash movement |
| Financial adjustments | 100 | Cash nature not established |

The evidence register blocks DSO, DPO, DIO, CCC, operating cash flow, verified cash receipts, and verified cash payments.

## Phase 8.2 preparation

Phase 8.2:

- Loads the exact AR reconciliation source.
- Parses invoice and due dates.
- Creates numeric amount fields.
- Normalizes qualification labels.
- Separates qualified and restricted populations.
- Produces AP summary datasets.
- Generates validation and dataset registers.

The Phase 8.2 validation report contains 12 checks:

| Check | Actual | Expected | Status |
|---|---:|---:|---|
| AR invoice date parse | 12,327 | 12,327 | PASS |
| AR due date parse | 30,965 | 30,965 | PASS |
| AR qualified date completeness | 6,621 | 6,621 | PASS |
| AR invoice date source count | 12,327 | 12,327 | PASS |
| AR due date source count | 30,965 | 30,965 | PASS |
| AR source row count | 30,965 | 30,965 | PASS |
| AR unique invoice ID | 30,965 | 30,965 | PASS |
| AR qualified count | 6,621 | 6,621 | PASS |
| AR restricted count | 24,344 | 24,344 | PASS |
| AR qualification total | 30,965 | 30,965 | PASS |
| AR qualified unique invoice ID | 6,621 | 6,621 | PASS |
| Raw AP invoice-level export | Not present | 800 invoice rows | LIMITATION |

The Phase 8.2 run summary reports overall QA status `PASS`, with the raw AP invoice-level export limitation explicitly recorded.

## Phase 8.3 analysis

Phase 8.3:

- Uses only qualified AR records.
- Applies the fixed reporting cutoff of 2026-06-30.
- Calculates positive-open balances.
- Calculates days past due and aging buckets.
- Creates the overdue collection queue.
- Creates customer count-based priority analysis.
- Creates Power BI fact and dimension outputs.
- Generates exception and validation reports.

## Phase 8.3 validation

The validation report contains 17 checks. Every check is `PASS`.

| Check | Actual | Expected | Status |
|---|---:|---:|---|
| Qualified AR rows | 6,621 | 6,621 | PASS |
| Positive-open invoice count | 1,393 | 1,393 | PASS |
| Overdue invoice count | 950 | 950 | PASS |
| P1 collection queue count | 582 | 582 | PASS |
| Aging bucket reconciliation | 1,393 | 1,393 | PASS |
| Aging bucket benchmarks | Exact bucket map | Exact bucket map | PASS |
| Customer dimension uniqueness | 300 | 300 | PASS |
| Customer dimension row count | 300 | 300 | PASS |
| Fact invoice ID uniqueness | 6,621 | 6,621 | PASS |
| Customer foreign-key coverage | 0 missing | 0 missing | PASS |
| Date dimension uniqueness | 582 | 582 | PASS |
| Invoice date key coverage | 0 missing | 0 missing | PASS |
| Due date key coverage | 0 missing | 0 missing | PASS |
| Collection queue row count | 950 | 950 | PASS |
| Collection queue ID match | 0 mismatches | 0 mismatches | PASS |
| Qualified date completeness | 0 missing | 0 missing | PASS |
| Balance profile reconciliation | 6,621 | 6,621 | PASS |

The aging benchmark map is:

| Bucket | Count |
|---|---:|
| NOT DUE | 443 |
| 01-30 DAYS | 191 |
| 31-60 DAYS | 126 |
| 61-90 DAYS | 51 |
| 90+ DAYS | 582 |

## Remaining issues

- The raw AP invoice-level export is not present; AP analysis remains summary-level.
- The extracted PBIP project was removed because its source paths were machine-specific.
- Power BI visual interactions require manual testing in Power BI Desktop.
- The final PBIX refresh configuration requires manual review.
- Raw source datasets require publication approval.

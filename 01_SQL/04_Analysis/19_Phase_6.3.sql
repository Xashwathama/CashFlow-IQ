-------------------- PHASE 6.3: AP OUTSTANDING LIABILITY & OVERDUE EXPOSURE -----------------------
-- Snapshot reference date: 2026-06-30

-- IMPORTANT:
-- 1. Do not join ap_supplementary to fli_vendor_bills.
-- 2. Do not treat PARTIAL gross invoice amount as outstanding.
-- 3. Do not combine currencies without FX conversion.
-- 4. Analyze the two AP sources independently.


-- Q1. AP SOURCE PROFILE BY CURRENCY AND STATUS
-- Establish invoice grain, gross value and date completeness.

SELECT UPPER(TRIM(currency)) AS currency,
UPPER(TRIM(status)) AS status_normalized,
COUNT(*) AS invoice_count,
COUNT(DISTINCT apid) AS distinct_ap_ids,
SUM(amount) AS gross_invoice_amount,
AVG(amount) AS average_invoice_amount,
SUM(invoice_date IS NULL) AS missing_invoice_dates,
SUM(due_date IS NULL) AS missing_due_dates,
SUM(paid_date IS NULL) AS missing_paid_dates,
MIN(invoice_date) AS first_invoice_date,
MAX(invoice_date) AS last_invoice_date,
MIN(due_date) AS earliest_due_date,
MAX(due_date) AS latest_due_date
FROM ap_supplementary
GROUP BY UPPER(TRIM(currency)), UPPER(TRIM(status))
ORDER BY currency, status_normalized;


-- Q2. AP STATUS AND DATE CONSISTENCY
-- Identify contradictory status/date combinations.

SELECT COUNT(*) AS total_invoices,
SUM(UPPER(TRIM(status)) = 'PAID') AS paid_invoices,
SUM(UPPER(TRIM(status)) = 'PAID'
AND paid_date IS NULL) AS paid_without_paid_date,
SUM(UPPER(TRIM(status)) IN ('OPEN', 'PARTIAL')
AND paid_date IS NOT NULL) AS unpaid_status_with_paid_date,
SUM(UPPER(TRIM(status)) NOT IN ('OPEN', 'PARTIAL', 'PAID')) AS unexpected_statuses,
SUM(invoice_date IS NULL) AS missing_invoice_dates,
SUM(due_date IS NULL) AS missing_due_dates,
SUM(invoice_date > DATE('2026-06-30')) AS future_invoice_dates,
SUM(due_date < invoice_date AND due_date IS NOT NULL
AND invoice_date IS NOT NULL) AS due_before_invoice,
SUM(paid_date < invoice_date AND paid_date IS NOT NULL
AND invoice_date IS NOT NULL) AS paid_before_invoice,
SUM(paid_date > due_date AND paid_date IS NOT NULL
AND due_date IS NOT NULL) AS paid_after_due_date
FROM ap_supplementary;


-- Q3. OPEN AND PARTIAL INVOICE OVERDUE EXPOSURE
-- Snapshot reference: 2026-06-30
-- Gross invoice amount is NOT the same as outstanding balance.

SELECT UPPER(TRIM(currency)) AS currency,
UPPER(TRIM(status)) AS status_normalized,
COUNT(*) AS invoice_count,
SUM(amount) AS gross_invoice_amount,
SUM(CASE
WHEN due_date < DATE('2026-06-30')
THEN 1 ELSE 0 END
) AS overdue_invoice_count,
SUM(CASE
WHEN due_date < DATE('2026-06-30')
THEN amount ELSE 0 END
) AS overdue_gross_invoice_exposure,
SUM(CASE
WHEN due_date >= DATE('2026-06-30')
THEN 1 ELSE 0 END
) AS not_yet_overdue_count,
SUM(due_date IS NULL) AS missing_due_date_count,
MAX(CASE
WHEN due_date < DATE('2026-06-30') 
THEN DATEDIFF(DATE('2026-06-30'),
due_date) ELSE 0 END
) AS maximum_days_overdue
FROM ap_supplementary
WHERE UPPER(TRIM(status)) IN ('OPEN', 'PARTIAL')
GROUP BY UPPER(TRIM(currency)), UPPER(TRIM(status))
ORDER BY currency, status_normalized;


-- Q4. AP AGING DISTRIBUTION BY CURRENCY AND STATUS
-- Separates open and partial invoice exposure.

SELECT UPPER(TRIM(currency)) AS currency,
UPPER(TRIM(status)) AS status_normalized,
CASE
WHEN due_date IS NULL
THEN 'MISSING DUE DATE'
WHEN due_date >= DATE('2026-06-30')
THEN 'NOT YET DUE'
WHEN DATEDIFF(DATE('2026-06-30'), due_date) BETWEEN 1 AND 30
THEN '1-30'
WHEN DATEDIFF(DATE('2026-06-30'), due_date) BETWEEN 31 AND 60
THEN '31-60'
WHEN DATEDIFF(DATE('2026-06-30'), due_date) BETWEEN 61 AND 90
THEN '61-90' ELSE '90+'
END AS ap_aging_bucket,
COUNT(*) AS invoice_count,
SUM(amount) AS gross_invoice_amount
FROM ap_supplementary
WHERE UPPER(TRIM(status)) IN ('OPEN', 'PARTIAL')
GROUP BY UPPER(TRIM(currency)), UPPER(TRIM(status)),
CASE
WHEN due_date IS NULL
THEN 'MISSING DUE DATE'
WHEN due_date >= DATE('2026-06-30')
THEN 'NOT YET DUE'
WHEN DATEDIFF(DATE('2026-06-30'), due_date) BETWEEN 1 AND 30
THEN '1-30'
WHEN DATEDIFF(DATE('2026-06-30'), due_date) BETWEEN 31 AND 60
THEN '31-60'
WHEN DATEDIFF(DATE('2026-06-30'), due_date) BETWEEN 61 AND 90
THEN '61-90' ELSE '90+' END
ORDER BY currency, status_normalized, ap_aging_bucket;


-- Q5. PAID INVOICE PAYMENT PERFORMANCE
-- Independently verify the zero-late-payment result.

SELECT UPPER(TRIM(currency)) AS currency,
COUNT(*) AS paid_invoice_count,
SUM(paid_date IS NULL) AS missing_paid_date_count,
SUM(paid_date IS NOT NULL
AND invoice_date IS NOT NULL
) AS valid_payment_date_count,
AVG(CASE WHEN paid_date IS NOT NULL AND invoice_date IS NOT NULL
THEN DATEDIFF(paid_date, invoice_date) END) AS average_days_to_pay,
SUM(paid_date > due_date AND paid_date IS NOT NULL
AND due_date IS NOT NULL) AS late_paid_invoice_count,
SUM(paid_date = due_date AND paid_date IS NOT NULL
AND due_date IS NOT NULL) AS paid_exactly_on_due_date,
SUM(paid_date < due_date AND paid_date IS NOT NULL
AND due_date IS NOT NULL) AS early_paid_invoice_count
FROM ap_supplementary
WHERE UPPER(TRIM(status)) = 'PAID'
GROUP BY UPPER(TRIM(currency))
ORDER BY currency;


-- Q6. AP SOURCE 2: VENDOR BILL PAYMENT RECONCILIATION
-- Analyze fli_vendor_bills independently.
-- Aggregate payments before joining to prevent fanout.
WITH payment_by_bill AS (
SELECT bill_id,
COUNT(*) AS linked_payment_count,
SUM(amount) AS total_linked_payment_amount,
SUM(amount < 0) AS negative_payment_count,
SUM(payment_date IS NULL) AS missing_payment_dates,
SUM(transaction_fee > amount AND amount >= 0) AS fee_exceeds_payment_count
FROM fli_payments
WHERE bill_id IS NOT NULL
GROUP BY bill_id)
SELECT b.bill_id, b.account_id, b.payment_status, b.amount_due, b.due_date,
COALESCE(p.linked_payment_count, 0) AS linked_payment_count,
COALESCE(p.total_linked_payment_amount, 0) AS total_linked_payment_amount,
b.amount_due - COALESCE(p.total_linked_payment_amount, 0) AS calculated_bill_balance,
CASE WHEN p.bill_id IS NULL THEN 'NO LINKED PAYMENT'
WHEN p.total_linked_payment_amount < 0 THEN 'NEGATIVE PAYMENT TOTAL'
WHEN p.total_linked_payment_amount > b.amount_due THEN 'PAYMENTS EXCEED BILL'
WHEN p.total_linked_payment_amount = b.amount_due THEN 'FULLY MATCHED'
WHEN p.total_linked_payment_amount > 0 THEN 'PARTIALLY MATCHED'
ELSE 'NO PAYMENT AMOUNT'
END AS reconciliation_status
FROM fli_vendor_bills b
LEFT JOIN payment_by_bill p ON b.bill_id = p.bill_id
ORDER BY b.bill_id;


-- Q7. VENDOR BILL PAYMENT INTEGRITY SUMMARY
SELECT COUNT(*) AS total_vendor_bills,
COUNT(DISTINCT bill_id) AS distinct_bill_ids,
SUM(amount_due IS NULL) AS missing_bill_amounts,
SUM(amount_due < 0) AS negative_bill_amounts,
SUM(due_date IS NULL) AS missing_bill_due_dates,
SUM(LOWER(TRIM(payment_status))
NOT IN ('paid', 'pending', 'overdue')
) AS unexpected_payment_statuses
FROM fli_vendor_bills;


-- Q8. PAYMENT TABLE BILL-LINKAGE QUALITY
SELECT COUNT(*) AS total_payment_records,
COUNT(DISTINCT payment_id) AS distinct_payment_ids,
SUM(bill_id IS NOT NULL) AS bill_linked_payments,
SUM(bill_id IS NULL) AS payments_without_bill_id,
SUM(invoice_id IS NOT NULL) AS invoice_linked_payments,
SUM(bill_id IS NOT NULL AND invoice_id IS NOT NULL
) AS payments_with_both_ids,
SUM(bill_id IS NULL AND invoice_id IS NULL
) AS payments_without_either_id,
SUM(amount IS NULL) AS missing_payment_amounts,
SUM(amount < 0) AS negative_payment_amounts,
SUM(payment_date IS NULL) AS missing_payment_dates,
SUM(transaction_fee > amount
AND amount >= 0) AS fee_exceeds_payment_count
FROM fli_payments;


-- Q9. ORPHANED BILL PAYMENT REFERENCES
SELECT p.payment_id, p.bill_id, p.invoice_id, p.amount, p.payment_date
FROM fli_payments p
LEFT JOIN fli_vendor_bills b ON p.bill_id = b.bill_id
WHERE p.bill_id IS NOT NULL AND b.bill_id IS NULL
ORDER BY p.payment_id;
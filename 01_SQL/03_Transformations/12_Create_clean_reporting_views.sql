----- Create clean reporting views — one SQL batch -----
USE cashflow_iq;

-- =====================================================
-- 1. CLEAN AR INVOICE DATA
-- Preserve original due dates; flag term inconsistencies.
-- =====================================================

CREATE OR REPLACE VIEW v_ar_invoice_clean AS
SELECT i.invoice_id, i.customer_id, c.customer_name, c.segment,
i.invoice_date, i.due_date, i.invoice_amount, c.payment_terms_days,
DATEDIFF(i.due_date, i.invoice_date) AS actual_term_days,
CASE WHEN i.invoice_date IS NULL THEN 'MISSING INVOICE DATE'
WHEN i.due_date IS NULL THEN 'MISSING DUE DATE'
WHEN i.due_date = DATE_ADD(i.invoice_date,
INTERVAL c.payment_terms_days DAY) THEN 'MATCH'
ELSE 'TERM MISMATCH' END AS term_check
FROM invoices i
LEFT JOIN customers c ON i.customer_id = c.customer_id;


-- =====================================================
-- 2. CREATE AR SNAPSHOT AS OF 30 JUNE 2026
-- Only include invoices issued on/before the cutoff.
-- Only count payments applied on/before the cutoff.
-- =====================================================

CREATE OR REPLACE VIEW v_ar_snapshot_20260630 AS
SELECT i.invoice_id, i.customer_id, i.customer_name,
i.segment, i.invoice_date, i.due_date, i.invoice_amount,
COALESCE(a.applied_amount, 0) AS applied_amount,
ROUND(i.invoice_amount - COALESCE(a.applied_amount, 0), 2) AS outstanding_balance,

CASE WHEN COALESCE(a.applied_amount, 0) = 0 THEN 'UNPAID'
WHEN COALESCE(a.applied_amount, 0) < i.invoice_amount - 0.01 THEN 'PARTIALLY PAID'
WHEN COALESCE(a.applied_amount, 0) <= i.invoice_amount + 0.01 THEN 'SETTLED'
ELSE 'OVERPAID' END AS payment_status,

CASE WHEN i.due_date IS NULL THEN 'MISSING DUE DATE'
WHEN i.due_date > '2026-06-30' THEN 'NOT DUE'
WHEN i.invoice_amount - COALESCE(a.applied_amount, 0) <= 0.01 THEN 'NO OUTSTANDING'
WHEN DATEDIFF('2026-06-30', i.due_date) <= 30 THEN '1-30 DAYS'
WHEN DATEDIFF('2026-06-30', i.due_date) <= 60 THEN '31-60 DAYS'
WHEN DATEDIFF('2026-06-30', i.due_date) <= 90 THEN '61-90 DAYS'
ELSE '90+ DAYS' END AS aging_bucket,

CASE WHEN i.due_date IS NULL THEN NULL 
ELSE GREATEST(DATEDIFF('2026-06-30', i.due_date),0)
END AS days_past_due
FROM v_ar_invoice_clean i
LEFT JOIN (SELECT invoice_id,
SUM(applied_amount) AS applied_amount
FROM payment_applications
WHERE applied_date <= '2026-06-30'
GROUP BY invoice_id) a ON i.invoice_id = a.invoice_id
WHERE i.invoice_date <= '2026-06-30';


-- =====================================================
-- 3. CLEAN AP SUPPLEMENTARY DATA
-- Normalize text for reporting; retain original fields.
-- =====================================================

CREATE OR REPLACE VIEW v_ap_supplementary_clean AS
SELECT TRIM(apid) AS apid, TRIM(vendor) AS vendor,
invoice_date, due_date, amount, UPPER(TRIM(currency)) AS currency,
UPPER(TRIM(status)) AS payment_status, paid_date, TRIM(terms) AS terms,

CASE WHEN UPPER(TRIM(status)) = 'PAID'
AND paid_date IS NOT NULL THEN 'CONSISTENT'
WHEN UPPER(TRIM(status)) <> 'PAID'
AND paid_date IS NULL THEN 'CONSISTENT'
ELSE 'REVIEW' END AS payment_date_check
FROM ap_supplementary;


-- =====================================================
-- 4. QUICK OUTPUT CHECK
-- =====================================================

SELECT payment_status,
COUNT(*) AS invoice_count,
ROUND(SUM(invoice_amount), 2) AS invoiced_amount,
ROUND(SUM(applied_amount), 2) AS applied_amount,
ROUND(SUM(outstanding_balance), 2) AS outstanding_amount
FROM v_ar_snapshot_20260630
GROUP BY payment_status
ORDER BY payment_status;


SELECT aging_bucket,
COUNT(*) AS invoice_count,
ROUND(SUM(outstanding_balance), 2) AS outstanding_amount
FROM v_ar_snapshot_20260630
WHERE outstanding_balance > 0.01
GROUP BY aging_bucket
ORDER BY FIELD(aging_bucket, 'MISSING DUE DATE','NOT DUE','1-30 DAYS',
'31-60 DAYS','61-90 DAYS','90+ DAYS','NO OUTSTANDING');


SELECT term_check,
COUNT(*) AS invoice_count
FROM v_ar_invoice_clean
GROUP BY term_check
ORDER BY invoice_count DESC;


SELECT payment_date_check,
COUNT(*) AS bill_count
FROM v_ap_supplementary_clean
GROUP BY payment_date_check;


-----------------------------------------------------------------------------------------------
----- Investigate reporting exceptions -----

USE cashflow_iq;

-- 1. AR snapshot reconciliation
SELECT COUNT(*) AS snapshot_invoices,
SUM(invoice_amount) AS total_invoiced,
SUM(applied_amount) AS total_applied,
SUM(outstanding_balance) AS net_outstanding,
SUM(CASE WHEN outstanding_balance > 0.01 THEN outstanding_balance ELSE 0 END) AS positive_outstanding
FROM v_ar_snapshot_20260630;


-- 2. Investigate missing invoice dates
SELECT COUNT(*) AS missing_invoice_dates,
SUM(CASE WHEN due_date IS NULL THEN 1 ELSE 0 END) AS missing_both_or_due_date,
SUM(CASE WHEN due_date IS NOT NULL THEN 1 ELSE 0 END) AS due_date_available
FROM v_ar_invoice_clean
WHERE invoice_date IS NULL;


-- 3. Investigate term mismatches
SELECT payment_terms_days, actual_term_days,
COUNT(*) AS invoice_count
FROM v_ar_invoice_clean
WHERE term_check = 'TERM MISMATCH'
GROUP BY payment_terms_days, actual_term_days
ORDER BY invoice_count DESC
LIMIT 20;


-- 4. Check invoice dates excluded from snapshot
SELECT COUNT(*) AS missing_invoice_date_records,
COUNT(CASE WHEN invoice_date > '2026-06-30' THEN 1 END) AS future_invoice_records
FROM v_ar_invoice_clean
WHERE invoice_date IS NULL OR invoice_date > '2026-06-30';


-- 5. Investigate overpaid invoices
SELECT invoice_id, customer_id, customer_name, 
invoice_amount, applied_amount, outstanding_balance
FROM v_ar_snapshot_20260630
WHERE payment_status = 'OVERPAID'
ORDER BY outstanding_balance
LIMIT 30;


-- 6. AP payment status distribution
SELECT payment_status, payment_date_check,
COUNT(*) AS bill_count,
ROUND(SUM(amount), 2) AS total_amount
FROM v_ap_supplementary_clean
GROUP BY payment_status, payment_date_check
ORDER BY payment_status;


--------------------------------------------
SELECT * FROM v_ap_supplementary_clean;     
SELECT * FROM v_ar_invoice_clean;           
SELECT * FROM v_ar_snapshot_20260630;
--------------------------------------------


----- Root-cause investigation -----
-- =====================================================
-- 1. INVOICE DATE PROFILE
-- Understand the overall date range and missing values.
-- =====================================================

SELECT COUNT(*) AS total_invoices,
MIN(invoice_date) AS earliest_invoice_date,
MAX(invoice_date) AS latest_invoice_date,
MIN(due_date) AS earliest_due_date,
MAX(due_date) AS latest_due_date,
SUM(invoice_date IS NULL) AS missing_invoice_dates,
SUM(due_date IS NULL) AS missing_due_dates,
SUM(invoice_date > '2026-06-30') AS future_invoice_dates
FROM invoices;


-- =====================================================
-- 2. INVESTIGATE MISSING INVOICE DATES
-- Inspect actual records and their due dates.
-- =====================================================

SELECT invoice_id, customer_id, invoice_date, due_date, invoice_amount
FROM invoices
WHERE invoice_date IS NULL
ORDER BY due_date
LIMIT 30;


-- =====================================================
-- 3. INVESTIGATE INVALID DATE SEQUENCES
-- Due date earlier than invoice date.
-- =====================================================

SELECT invoice_id, customer_id,  invoice_date, due_date,
DATEDIFF(due_date, invoice_date) AS actual_term_days, invoice_amount
FROM invoices
WHERE invoice_date IS NOT NULL AND due_date IS NOT NULL AND due_date < invoice_date
ORDER BY actual_term_days
LIMIT 30;


-- =====================================================
-- 4. INVESTIGATE UNUSUALLY LONG PAYMENT TERMS
-- Actual term exceeds 90 days.
-- =====================================================

SELECT i.invoice_id, i.customer_id, i.invoice_date, i.due_date,
DATEDIFF(i.due_date, i.invoice_date) AS actual_term_days,
c.payment_terms_days, i.invoice_amount
FROM invoices i
LEFT JOIN customers c ON i.customer_id = c.customer_id
WHERE DATEDIFF(i.due_date, i.invoice_date) > 90
ORDER BY actual_term_days DESC
LIMIT 30;


-- =====================================================
-- 5. PAYMENT ALLOCATION VS ORIGINAL PAYMENT AMOUNT
-- Check whether applications exceed individual payments.
-- =====================================================

SELECT p.payment_id, p.customer_id, p.payment_amount,
SUM(pa.applied_amount) AS total_applied,
ROUND(p.payment_amount - SUM(pa.applied_amount), 2) AS unapplied_amount
FROM payments p
JOIN payment_applications pa ON p.payment_id = pa.payment_id
GROUP BY p.payment_id, p.customer_id, p.payment_amount
HAVING SUM(pa.applied_amount) > p.payment_amount + 0.01
ORDER BY total_applied DESC
LIMIT 30;


-- =====================================================
-- 6. CHECK CUSTOMER MISMATCH IN PAYMENT APPLICATIONS
-- =====================================================

SELECT pa.application_id, pa.payment_id, pa.invoice_id,i.customer_id AS invoice_customer, 
p.customer_id AS payment_customer, pa.applied_amount, pa.applied_date
FROM payment_applications pa
JOIN invoices i ON pa.invoice_id = i.invoice_id
JOIN payments p ON pa.payment_id = p.payment_id
WHERE i.customer_id <> p.customer_id
ORDER BY pa.applied_amount DESC
LIMIT 30;


-- =====================================================
-- 7. OVERPAID INVOICE APPLICATION BREAKDOWN
-- =====================================================

SELECT pa.invoice_id, pa.application_id, pa.payment_id, pa.applied_amount, pa.applied_date, 
p.payment_amount, p.customer_id AS payment_customer, i.customer_id AS invoice_customer
FROM payment_applications pa
JOIN invoices i ON pa.invoice_id = i.invoice_id
JOIN payments p ON pa.payment_id = p.payment_id
WHERE pa.invoice_id IN (
SELECT invoice_id
FROM v_ar_snapshot_20260630
WHERE payment_status = 'OVERPAID' AND pa.applied_date <= '2026-06-30')
ORDER BY pa.invoice_id, pa.applied_date;



-----------------------------------------------------------------------------------------------
----- Confirm systematic patterns and overpayments -----
-- =====================================================
-- 1. DATE ANOMALY PATTERNS
-- Identify repeated invoice/due-date combinations.
-- =====================================================

SELECT invoice_date, due_date,
DATEDIFF(due_date, invoice_date) AS actual_term_days,
COUNT(*) AS invoice_count,
ROUND(SUM(invoice_amount), 2) AS total_invoice_amount
FROM invoices
WHERE invoice_date IS NOT NULL AND due_date IS NOT NULL
AND (due_date < invoice_date OR DATEDIFF(due_date, invoice_date) > 90)
GROUP BY invoice_date, due_date
ORDER BY invoice_count DESC
LIMIT 30;


-- =====================================================
-- 2. MISSING DATE CONCENTRATION
-- Check whether missing dates share common due dates.
-- =====================================================

SELECT due_date, COUNT(*) AS invoice_count,
COUNT(DISTINCT customer_id) AS affected_customers,
ROUND(SUM(invoice_amount), 2) AS invoice_amount
FROM invoices
WHERE invoice_date IS NULL
GROUP BY due_date
ORDER BY invoice_count DESC
LIMIT 20;


-- =====================================================
-- 3. OVERPAID INVOICE RECONCILIATION
-- Only applications recorded by June 30, 2026.
-- =====================================================

SELECT i.invoice_id, i.customer_id, i.invoice_amount,
COUNT(pa.application_id) AS application_count,
COUNT(DISTINCT pa.payment_id) AS payment_count,
ROUND(SUM(pa.applied_amount), 2) AS applied_amount,
ROUND(SUM(pa.applied_amount) - i.invoice_amount, 2) AS overpaid_amount,
MAX(pa.applied_date) AS latest_application_date
FROM invoices i
JOIN payment_applications pa ON i.invoice_id = pa.invoice_id AND pa.applied_date <= '2026-06-30'
WHERE i.invoice_date <= '2026-06-30'
GROUP BY i.invoice_id, i.customer_id, i.invoice_amount
HAVING SUM(pa.applied_amount) > i.invoice_amount + 0.01
ORDER BY overpaid_amount DESC;


-- =====================================================
-- 4. COMPARE ALL-TIME VS JUNE 30 APPLICATIONS
-- Determine whether later applications affect overpayments.
-- =====================================================

SELECT i.invoice_id, i.invoice_amount,
ROUND(SUM(CASE WHEN pa.applied_date <= '2026-06-30'
THEN pa.applied_amount ELSE 0 END), 2) AS applied_by_cutoff,
ROUND(SUM(pa.applied_amount), 2) AS applied_all_time,
ROUND(SUM(pa.applied_amount) - SUM(CASE WHEN pa.applied_date <= '2026-06-30' 
THEN pa.applied_amount ELSE 0 END), 2) AS post_cutoff_applications
FROM invoices i
JOIN payment_applications pa ON i.invoice_id = pa.invoice_id
WHERE i.invoice_date <= '2026-06-30'
GROUP BY i.invoice_id, i.invoice_amount
HAVING SUM(pa.applied_amount) > i.invoice_amount + 0.01
ORDER BY post_cutoff_applications DESC
LIMIT 30;


-- =====================================================
-- 5. CLASSIFY OVERPAID INVOICES
-- Single vs multiple applications.
-- =====================================================

SELECT CASE WHEN application_count = 1 THEN 'SINGLE APPLICATION'
WHEN payment_count = 1 THEN 'MULTIPLE APPLICATIONS - ONE PAYMENT'
ELSE 'MULTIPLE PAYMENTS' END AS allocation_pattern,
COUNT(*) AS invoice_count,
ROUND(SUM(overpaid_amount), 2) AS total_overpaid
FROM (SELECT i.invoice_id,
COUNT(pa.application_id) AS application_count,
COUNT(DISTINCT pa.payment_id) AS payment_count,
SUM(pa.applied_amount) - i.invoice_amount AS overpaid_amount
FROM invoices i
JOIN payment_applications pa ON i.invoice_id = pa.invoice_id
AND pa.applied_date <= '2026-06-30'
WHERE i.invoice_date <= '2026-06-30'
GROUP BY i.invoice_id, i.invoice_amount
HAVING SUM(pa.applied_amount) > i.invoice_amount + 0.01) x
GROUP BY allocation_pattern
ORDER BY invoice_count DESC;
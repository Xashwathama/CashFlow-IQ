----- KPI readiness and cross-table reconciliation -----
# Step 1 — Run this SQL batch

USE cashflow_iq;
-- =========================================================
-- QUERY 1: Check whether inventory / COGS / purchase sources exist
-- This determines whether DIO and CCC can be calculated.
-- =========================================================
SELECT table_name
FROM information_schema.tables
WHERE table_schema = DATABASE()
AND (LOWER(table_name) LIKE '%invent%'
OR LOWER(table_name) LIKE '%stock%'
OR LOWER(table_name) LIKE '%cogs%'
OR LOWER(table_name) LIKE '%cost%'
OR LOWER(table_name) LIKE '%purchase%'
OR LOWER(table_name) LIKE '%warehouse%')
ORDER BY table_name;


-- =========================================================
-- QUERY 2: Reconcile invoice amounts against payment applications
-- =========================================================
WITH invoice_applications AS (SELECT invoice_id,
SUM(applied_amount) AS total_applied
FROM payment_applications
GROUP BY invoice_id),
invoice_check AS (SELECT i.invoice_id, i.invoice_amount,
COALESCE(a.total_applied, 0) AS total_applied,
i.invoice_amount - COALESCE(a.total_applied, 0) AS calculated_outstanding
FROM invoices i
LEFT JOIN invoice_applications a ON i.invoice_id = a.invoice_id)
SELECT CASE
WHEN total_applied = 0 THEN 'NO PAYMENT APPLIED'
WHEN calculated_outstanding > 0.01 THEN 'PARTIALLY PAID'
WHEN calculated_outstanding < -0.01 THEN 'OVERPAID'
ELSE 'FULLY PAID'
END AS reconciliation_status,
COUNT(*) AS invoice_count,
ROUND(SUM(invoice_amount), 2) AS invoice_amount,
ROUND(SUM(total_applied), 2) AS applied_amount,
ROUND(SUM(calculated_outstanding), 2) AS outstanding_amount
FROM invoice_check
GROUP BY reconciliation_status
ORDER BY reconciliation_status;


-- =========================================================
-- QUERY 3: Check payment application dates against actual payment dates
-- =========================================================
SELECT COUNT(*) AS total_application_rows,
SUM(p.payment_date IS NULL) AS missing_payment_dates,
SUM(p.payment_date IS NOT NULL AND pa.applied_date < p.payment_date) 
AS applications_before_payment_date,
SUM(p.payment_date IS NOT NULL AND pa.applied_date > p.payment_date) 
AS applications_after_payment_date,
SUM(p.payment_date IS NOT NULL AND pa.applied_date = p.payment_date) 
AS applications_on_payment_date
FROM payment_applications pa
LEFT JOIN payments p ON pa.payment_id = p.payment_id;


-- =========================================================
-- QUERY 4: Settlement timing for fully paid invoices
-- Uses actual payment_date, not applied_date.
-- Fully paid means applied amount is within 0.01 of invoice amount or greater.
-- =========================================================
WITH invoice_settlement AS (SELECT i.invoice_id, 
i.invoice_date, i.due_date, i.invoice_amount,
COALESCE(SUM(pa.applied_amount), 0) AS total_applied,
MAX(p.payment_date) AS last_payment_date
FROM invoices i
LEFT JOIN payment_applications pa ON i.invoice_id = pa.invoice_id
LEFT JOIN payments p ON pa.payment_id = p.payment_id
GROUP BY i.invoice_id, i.invoice_date, i.due_date, i.invoice_amount)
SELECT COUNT(*) AS fully_paid_invoice_count,
ROUND(AVG(DATEDIFF(last_payment_date, invoice_date)), 2) AS avg_days_from_invoice_to_last_payment,
ROUND(AVG(DATEDIFF(last_payment_date, due_date)), 2) AS avg_days_early_or_late,
SUM(DATEDIFF(last_payment_date, due_date) > 0) AS invoices_paid_late,
SUM(DATEDIFF(last_payment_date, due_date) <= 0) AS invoices_paid_on_time_or_early,
MIN(last_payment_date) AS first_settlement_date,
MAX(last_payment_date) AS last_settlement_date
FROM invoice_settlement
WHERE total_applied >= invoice_amount - 0.01 AND last_payment_date IS NOT NULL;


-- =========================================================
-- QUERY 5: Customer-level late-payment behaviour
-- Only fully settled invoices are included.
-- =========================================================
WITH invoice_settlement AS (SELECT i.invoice_id,
i.customer_id, i.due_date, i.invoice_amount,
COALESCE(SUM(pa.applied_amount), 0) AS total_applied,
MAX(p.payment_date) AS last_payment_date
FROM invoices i
LEFT JOIN payment_applications pa ON i.invoice_id = pa.invoice_id
LEFT JOIN payments p ON pa.payment_id = p.payment_id
GROUP BY i.invoice_id, i.customer_id, i.due_date, i.invoice_amount),
settled_invoices AS (SELECT invoice_id, customer_id,
DATEDIFF(last_payment_date, due_date) AS days_early_or_late
FROM invoice_settlement
WHERE total_applied >= invoice_amount - 0.01 AND last_payment_date IS NOT NULL)
SELECT c.customer_id, c.customer_name, c.segment,
COUNT(s.invoice_id) AS fully_paid_invoices,
SUM(s.days_early_or_late > 0) AS late_paid_invoices,
ROUND(100.0 * SUM(s.days_early_or_late > 0) / NULLIF(COUNT(s.invoice_id), 0), 2) 
AS late_payment_percentage,
ROUND(AVG(s.days_early_or_late), 2) AS avg_days_early_or_late, c.payment_terms_days
FROM customers c
LEFT JOIN settled_invoices s ON c.customer_id = s.customer_id
GROUP BY c.customer_id, c.customer_name, c.segment, c.payment_terms_days
HAVING COUNT(s.invoice_id) > 0
ORDER BY late_payment_percentage DESC, late_paid_invoices DESC;


-- =========================================================
-- QUERY 6: Check invoice and due-date coverage in dim_date
-- =========================================================
SELECT COUNT(*) AS total_invoices,
SUM(invoice_date_key.date_key IS NULL) AS invoice_dates_missing_from_dim_date,
SUM(due_date_key.date_key IS NULL) AS due_dates_missing_from_dim_date,
MIN(i.invoice_date) AS first_invoice_date,
MAX(i.invoice_date) AS last_invoice_date,
MIN(i.due_date) AS first_due_date,
MAX(i.due_date) AS last_due_date
FROM invoices i
LEFT JOIN dim_date invoice_date_key ON i.invoice_date = invoice_date_key.date_key
LEFT JOIN dim_date due_date_key ON i.due_date = due_date_key.date_key;


-- =========================================================
-- QUERY 7: Profile supplementary AP dataset by currency and status
-- =========================================================
SELECT Currency, `Status`,
COUNT(*) AS bill_count,
ROUND(SUM(Amount), 2) AS total_amount,
SUM(PaidDate IS NULL) AS missing_paid_dates,
SUM(PaidDate IS NOT NULL) AS populated_paid_dates,
SUM(PaidDate IS NOT NULL AND PaidDate > DueDate) AS paid_after_due_date,
MIN(InvoiceDate) AS first_invoice_date,
MAX(InvoiceDate) AS last_invoice_date
FROM Dataset_sheet1
GROUP BY Currency, `Status`
ORDER BY Currency, `Status`;


-- =========================================================
-- QUERY 8: Check APID uniqueness and basic AP data quality
-- =========================================================
SELECT COUNT(*) AS total_rows,
COUNT(DISTINCT APID) AS unique_apids,
COUNT(*) - COUNT(DISTINCT APID) AS duplicate_apid_count,
SUM(APID IS NULL OR TRIM(APID) = '') AS missing_apids,
SUM(Vendor IS NULL OR TRIM(Vendor) = '') AS missing_vendors,
SUM(Amount IS NULL) AS missing_amounts,
SUM(Amount <= 0) AS non_positive_amounts,
SUM(Currency IS NULL OR TRIM(Currency) = '') AS missing_currencies,
SUM(DueDate IS NULL) AS missing_due_dates,
SUM(PaidDate IS NOT NULL AND PaidDate < InvoiceDate) AS paid_before_invoice_date
FROM Dataset_sheet1;


-- =========================================================
-- QUERY 9: Recheck FLI payments that reference both invoices and bills
-- Never assume these payments can be counted in both AR and AP.
-- =========================================================
SELECT CASE WHEN si.account_id = vb.account_id 
THEN 'SAME ACCOUNT' ELSE 'DIFFERENT ACCOUNTS'
END AS account_match,
CASE WHEN ia.currency = ba.currency 
THEN 'SAME CURRENCY' ELSE 'DIFFERENT CURRENCIES'
END AS currency_match,
COUNT(*) AS payment_count,
ROUND(SUM(fp.amount), 2) AS total_payment_amount
FROM fli_payments fp
INNER JOIN fli_sales_invoices si ON fp.invoice_id = si.id
INNER JOIN fli_vendor_bills vb ON fp.bill_id = vb.id
LEFT JOIN fli_accounts ia ON si.account_id = ia.id
LEFT JOIN fli_accounts ba ON vb.account_id = ba.id
GROUP BY account_match, currency_match
ORDER BY account_match, currency_match;


-- =========================================================
-- QUERY 10: Confirm account currency and account-type coverage
-- =========================================================
SELECT currency, account_type,
COUNT(*) AS account_count,
ROUND(SUM(balance), 2) AS summed_balance
FROM fli_accounts
GROUP BY currency, account_type
ORDER BY currency, account_type;


-----------------------------------------------------------------------------------------------
-- Resolve date dimension, settlement classification and table-name mismatches --
USE cashflow_iq;
-- =========================================================
-- QUERY 1: Find actual table names for AP and inventory sources
-- =========================================================
SELECT table_name
FROM information_schema.tables
WHERE table_schema = DATABASE()
AND (LOWER(table_name) LIKE '%dataset%'
OR LOWER(table_name) LIKE '%ap%'
OR LOWER(table_name) LIKE '%invent%'
OR LOWER(table_name) LIKE '%stock%'
OR LOWER(table_name) LIKE '%cogs%'
OR LOWER(table_name) LIKE '%purchase%')
ORDER BY table_name;


-- =========================================================
-- QUERY 2: Inspect the exact dim_date structure
-- =========================================================
SELECT column_name, column_type, is_nullable, column_key
FROM information_schema.columns
WHERE table_schema = DATABASE() AND table_name = 'dim_date'
ORDER BY ordinal_position;


-- =========================================================
-- QUERY 3: Inspect actual date dimension records
-- =========================================================
SELECT * FROM dim_date
ORDER BY 1
LIMIT 10;


-- =========================================================
-- QUERY 4: Inspect FLI table structures
-- =========================================================
SELECT table_name, ordinal_position, column_name, column_type, is_nullable, column_key
FROM information_schema.columns
WHERE table_schema = DATABASE()
AND table_name IN ('fli_accounts', 'fli_sales_invoices', 'fli_vendor_bills', 'fli_payments')
ORDER BY table_name, ordinal_position;


-- =========================================================
-- QUERY 5: Inspect columns of any discovered AP dataset table
-- =========================================================
SELECT table_name, ordinal_position, column_name, column_type
FROM information_schema.columns
WHERE table_schema = DATABASE()
AND (LOWER(table_name) LIKE '%dataset%'
OR LOWER(table_name) LIKE '%ap%')
ORDER BY table_name, ordinal_position;


-- =========================================================
-- QUERY 6: Corrected AR settlement classification
-- Separates exactly settled, overpaid and unsettled invoices.
-- =========================================================
WITH invoice_settlement AS (SELECT i.invoice_id,
i.invoice_date, i.due_date, i.invoice_amount,
COALESCE(SUM(pa.applied_amount), 0) AS total_applied,
MAX(p.payment_date) AS last_payment_date
FROM invoices i
LEFT JOIN payment_applications pa ON i.invoice_id = pa.invoice_id
LEFT JOIN payments p ON pa.payment_id = p.payment_id
GROUP BY i.invoice_id, i.invoice_date, i.due_date, i.invoice_amount),
classified AS (SELECT *, CASE WHEN total_applied = 0 THEN 'NO PAYMENT'
WHEN total_applied < invoice_amount - 0.01 THEN 'PARTIALLY PAID'
WHEN total_applied <= invoice_amount + 0.01 THEN 'EXACTLY SETTLED'
ELSE 'OVERPAID'
END AS settlement_status
FROM invoice_settlement)
SELECT settlement_status,
COUNT(*) AS invoice_count,
ROUND(SUM(invoice_amount), 2) AS invoice_amount,
ROUND(SUM(total_applied), 2) AS applied_amount,
ROUND(SUM(invoice_amount - total_applied), 2) AS outstanding_or_excess,
SUM(last_payment_date IS NOT NULL
AND last_payment_date > due_date) AS settled_after_due_date,
ROUND(AVG(CASE WHEN last_payment_date IS NOT NULL
THEN DATEDIFF(last_payment_date, due_date) END)
,2) AS avg_days_from_due_date
FROM classified
GROUP BY settlement_status
ORDER BY settlement_status;


-- =========================================================
-- QUERY 7: Corrected customer settlement behaviour
-- Only exactly settled invoices are included.
-- =========================================================
WITH invoice_settlement AS (SELECT i.invoice_id, 
i.customer_id, i.invoice_amount, i.due_date,
COALESCE(SUM(pa.applied_amount), 0) AS total_applied,
MAX(p.payment_date) AS last_payment_date
FROM invoices i
LEFT JOIN payment_applications pa ON i.invoice_id = pa.invoice_id
LEFT JOIN payments p ON pa.payment_id = p.payment_id
GROUP BY i.invoice_id, i.customer_id, i.invoice_amount, i.due_date),
exactly_settled AS (SELECT invoice_id, customer_id,
DATEDIFF(last_payment_date, due_date) AS days_early_or_late
FROM invoice_settlement
WHERE total_applied BETWEEN invoice_amount - 0.01
AND invoice_amount + 0.01 AND last_payment_date IS NOT NULL)
SELECT c.customer_id, c.customer_name, c.segment, c.payment_terms_days,
COUNT(*) AS exactly_settled_invoices,
SUM(days_early_or_late > 0) AS late_invoices,
ROUND(100.0 * SUM(days_early_or_late > 0) / COUNT(*), 2) AS late_payment_percentage,
ROUND(AVG(days_early_or_late), 2) AS avg_days_early_or_late
FROM customers c
INNER JOIN exactly_settled s ON c.customer_id = s.customer_id
GROUP BY c.customer_id, c.customer_name, c.segment, c.payment_terms_days
ORDER BY late_payment_percentage DESC, exactly_settled_invoices DESC;


-- =========================================================
-- QUERY 8: Check date ranges in the main AR tables
-- =========================================================
SELECT 'INVOICES' AS source_table,
MIN(invoice_date) AS first_date,
MAX(invoice_date) AS last_date, COUNT(*) AS row_count
FROM invoices
UNION ALL
SELECT 'PAYMENTS',
MIN(payment_date),
MAX(payment_date), COUNT(*)
FROM payments
UNION ALL
SELECT 'PAYMENT_APPLICATIONS',
MIN(applied_date),
MAX(applied_date), COUNT(*)
FROM payment_applications;

# AR validation Completed
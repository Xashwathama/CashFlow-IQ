-- Query 1 — AP supplementary data quality:
SELECT COUNT(*) AS total_rows,
COUNT(DISTINCT apid) AS unique_apids,
COUNT(*) - COUNT(DISTINCT apid) AS duplicate_apids,
SUM(apid IS NULL OR TRIM(apid) = '') AS missing_apid,
SUM(vendor IS NULL OR TRIM(vendor) = '') AS missing_vendor,
SUM(invoice_date IS NULL) AS missing_invoice_date,
SUM(due_date IS NULL) AS missing_due_date,
SUM(amount IS NULL) AS missing_amount,
SUM(currency IS NULL OR TRIM(currency) = '') AS missing_currency,    SUM(paid_date IS NULL) AS missing_paid_date
FROM ap_supplementary;

-- Status distribution
SELECT UPPER(TRIM(status)) AS payment_status,
COUNT(*) AS row_count,
SUM(amount) AS total_amount
FROM ap_supplementary
GROUP BY UPPER(TRIM(status))
ORDER BY row_count DESC;


-- Query 2 — AP date and payment logic:
SELECT COUNT(*) AS total_rows,
SUM(due_date < invoice_date) AS due_before_invoice,
SUM(paid_date < invoice_date) AS paid_before_invoice,
SUM(paid_date < due_date) AS paid_before_due,
SUM(paid_date = due_date) AS paid_on_due_date,
SUM(paid_date > due_date) AS paid_after_due,
SUM(paid_date IS NOT NULL AND UPPER(TRIM(status)) LIKE '%PAID%') AS paid_date_with_paid_status,
SUM(paid_date IS NULL AND UPPER(TRIM(status)) LIKE '%PAID%') AS paid_status_without_paid_date
FROM ap_supplementary;


-- Query 3 — FLI payment-to-account reconciliation:
SELECT COUNT(*) AS total_payments,
SUM(fp.invoice_id IS NOT NULL) AS invoice_linked,
SUM(fp.bill_id IS NOT NULL) AS bill_linked,
SUM(fp.invoice_id IS NOT NULL AND fp.bill_id IS NOT NULL) AS dual_linked,
SUM(fp.invoice_id IS NULL AND fp.bill_id IS NULL) AS unassigned,
SUM(fp.invoice_id IS NOT NULL AND fp.bill_id IS NOT NULL
AND NOT (si.account_id <=> vb.account_id)) AS different_account_links,
SUM(fp.invoice_id IS NOT NULL AND fp.bill_id IS NOT NULL
AND NOT (ia.currency <=> ba.currency)) AS different_currency_links
FROM fli_payments fp
LEFT JOIN fli_sales_invoices si ON fp.invoice_id = si.invoice_id
LEFT JOIN fli_vendor_bills vb ON fp.bill_id = vb.bill_id
LEFT JOIN fli_accounts ia ON si.account_id = ia.account_id
LEFT JOIN fli_accounts ba ON vb.account_id = ba.account_id;


-- Query 4 — Inspect dual-linked payments:
SELECT fp.payment_id, fp.invoice_id, fp.bill_id, fp.amount,
si.account_id AS invoice_account,
vb.account_id AS bill_account,
ia.currency AS invoice_currency,
ba.currency AS bill_currency,
CASE WHEN si.account_id <=> vb.account_id THEN 'SAME ACCOUNT'
ELSE 'DIFFERENT ACCOUNTS'
END AS account_check,
CASE WHEN ia.currency <=> ba.currency THEN 'SAME CURRENCY'
ELSE 'DIFFERENT CURRENCIES'
END AS currency_check
FROM fli_payments fp
LEFT JOIN fli_sales_invoices si ON fp.invoice_id = si.invoice_id
LEFT JOIN fli_vendor_bills vb ON fp.bill_id = vb.bill_id
LEFT JOIN fli_accounts ia ON si.account_id = ia.account_id
LEFT JOIN fli_accounts ba ON vb.account_id = ba.account_id
WHERE fp.invoice_id IS NOT NULL
AND fp.bill_id IS NOT NULL
ORDER BY fp.amount DESC
LIMIT 30;


-- Query 5 — AP supplementary amount and currency profile:
SELECT currency,
COUNT(*) AS bill_count,
COUNT(DISTINCT vendor) AS unique_vendors,
SUM(amount) AS total_bill_amount,
AVG(amount) AS average_bill_amount,
MIN(amount) AS minimum_bill_amount,
MAX(amount) AS maximum_bill_amount,
SUM(amount < 0) AS negative_amounts,
SUM(amount = 0) AS zero_amounts
FROM ap_supplementary
GROUP BY currency
ORDER BY currency;


-- Query 6 — Date dimension coverage:
SELECT MIN(date_key) AS first_date,
MAX(date_key) AS last_date,
COUNT(*) AS calendar_days
FROM dim_date;
SELECT 'INVOICE DATE' AS date_type,
COUNT(DISTINCT i.invoice_date) AS distinct_source_dates,
COUNT(DISTINCT CASE
WHEN d.date_key IS NOT NULL THEN i.invoice_date
END) AS matched_dates,
COUNT(DISTINCT CASE
WHEN d.date_key IS NULL THEN i.invoice_date
END) AS missing_dates
FROM invoices i
LEFT JOIN dim_date d ON i.invoice_date = d.date_key
UNION ALL
SELECT 'DUE DATE',
COUNT(DISTINCT i.due_date),
COUNT(DISTINCT CASE
WHEN d.date_key IS NOT NULL THEN i.due_date
END),
COUNT(DISTINCT CASE
WHEN d.date_key IS NULL THEN i.due_date
END)
FROM invoices i
LEFT JOIN dim_date d ON i.due_date = d.date_key;


-- Query 7 — AR data cutoff alignment:
SELECT MAX(invoice_date) AS latest_invoice_date,
MAX(p.payment_date) AS latest_payment_date,
MAX(pa.applied_date) AS latest_application_date,
SUM(i.invoice_date > (SELECT MAX(payment_date) 
FROM payments)) AS invoices_after_latest_payment_date,
COUNT(*) AS total_invoices
FROM invoices i
CROSS JOIN payments p
CROSS JOIN payment_applications pa;

-- Corrected version:
SELECT 
(SELECT MAX(invoice_date) FROM invoices) AS latest_invoice_date,
(SELECT MAX(payment_date) FROM payments) AS latest_payment_date,
(SELECT MAX(applied_date) FROM payment_applications) AS latest_application_date,
(SELECT COUNT(*) FROM invoices
WHERE invoice_date > (SELECT MAX(payment_date) FROM payments)) AS invoices_after_latest_payment_date,
(SELECT COUNT(*) FROM invoices) AS total_invoices;



-- Query 8 — Customer late-payment pattern by segment:
WITH invoice_applications AS (SELECT i.invoice_id, 
i.customer_id, i.invoice_amount, i.due_date,
SUM(pa.applied_amount) AS total_applied,
MAX(pa.applied_date) AS final_payment_date
FROM invoices i
LEFT JOIN payment_applications pa ON i.invoice_id = pa.invoice_id
GROUP BY i.invoice_id, i.customer_id, i.invoice_amount, i.due_date),
settled AS (SELECT ia.*, c.segment,
DATEDIFF(ia.final_payment_date, ia.due_date) AS days_from_due
FROM invoice_applications ia
JOIN customers c ON ia.customer_id = c.customer_id
WHERE ia.total_applied BETWEEN ia.invoice_amount - 0.01
AND ia.invoice_amount + 0.01)
SELECT segment,
COUNT(*) AS exactly_settled_invoices,
SUM(days_from_due > 0) AS late_invoices,
ROUND(100.0 * SUM(days_from_due > 0) / COUNT(*), 2) AS late_payment_percentage,
ROUND(AVG(days_from_due), 2) AS avg_days_from_due,
ROUND(AVG(CASE WHEN days_from_due > 0 THEN days_from_due END), 2) AS avg_days_late
FROM settled
GROUP BY segment
ORDER BY late_payment_percentage DESC;


-----------------------------------------------------------------------------------------------
----- Validate invoice terms and prepare the AR cutoff ----- 
-- Query 1: Do invoice due dates match customer payment terms?
SELECT COUNT(*) AS total_invoices,
SUM(i.due_date = DATE_ADD(i.invoice_date,
INTERVAL c.payment_terms_days DAY)) AS exact_term_matches,
SUM(i.due_date <> DATE_ADD(i.invoice_date,
INTERVAL c.payment_terms_days DAY)) AS term_mismatches,
SUM(c.payment_terms_days IS NULL) AS missing_customer_terms,
ROUND(AVG(DATEDIFF(i.due_date, i.invoice_date)), 2) AS avg_actual_term_days,
ROUND(AVG(c.payment_terms_days), 2) AS avg_customer_term_days
FROM invoices i
LEFT JOIN customers c ON i.customer_id = c.customer_id;


-- Query 2: Due-date term mismatches by customer segment
SELECT c.segment,
COUNT(*) AS total_invoices,
SUM(i.due_date = DATE_ADD(i.invoice_date,
INTERVAL c.payment_terms_days DAY)) AS matching_invoices,
SUM(i.due_date <> DATE_ADD(i.invoice_date,
INTERVAL c.payment_terms_days DAY)) AS mismatching_invoices,
ROUND(100.0 * SUM(i.due_date <>
DATE_ADD(i.invoice_date, INTERVAL c.payment_terms_days DAY))/ COUNT(*), 2) AS mismatch_percentage,
ROUND(AVG(c.payment_terms_days), 2) AS avg_payment_terms
FROM invoices i
JOIN customers c ON i.customer_id = c.customer_id
GROUP BY c.segment
ORDER BY mismatch_percentage DESC;


-- Query 3: What payment terms are present in the customer table?
SELECT segment, payment_terms_days,
COUNT(*) AS customer_count
FROM customers
GROUP BY segment, payment_terms_days
ORDER BY segment, payment_terms_days;


-- Query 4: Exact dates missing from the date dimension
SELECT DISTINCT 'INVOICE DATE' AS date_type,
i.invoice_date AS missing_date
FROM invoices i
LEFT JOIN dim_date d ON i.invoice_date = d.date_key
WHERE d.date_key IS NULL
UNION
SELECT DISTINCT 'DUE DATE' AS date_type, 
i.due_date AS missing_date
FROM invoices i
LEFT JOIN dim_date d ON i.due_date = d.date_key
WHERE d.date_key IS NULL
ORDER BY date_type, missing_date;


-- Query 5: AP supplementary status by vendor and currency
SELECT vendor, currency, status,
    COUNT(*) AS bill_count,
    ROUND(SUM(amount), 2) AS total_amount,
    SUM(paid_date IS NOT NULL) AS bills_with_paid_date,
    SUM(paid_date IS NULL) AS bills_without_paid_date
FROM ap_supplementary
GROUP BY vendor, currency, status
ORDER BY vendor, currency, status;


-- Query 6: AP supplementary payment-date behaviour
SELECT
    MIN(invoice_date) AS first_invoice_date,
    MAX(invoice_date) AS last_invoice_date,
    MIN(due_date) AS first_due_date,
    MAX(due_date) AS last_due_date,
    MIN(paid_date) AS first_paid_date,
    MAX(paid_date) AS last_paid_date,
    COUNT(DISTINCT paid_date) AS distinct_paid_dates,
    COUNT(DISTINCT vendor) AS distinct_vendors,
    COUNT(DISTINCT currency) AS distinct_currencies
FROM ap_supplementary;
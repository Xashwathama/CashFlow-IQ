----------- SQL Peak investigation queries -----------

# A. Currency compatibility
-- Query 24 — Currency compatibility of dual-reference payments:
SELECT CASE
WHEN ia.currency = ba.currency THEN 'Same currency'
ELSE 'Different currencies'
END AS currency_relationship,
COUNT(*) AS payment_count,
ROUND(COUNT(*) * 100.0 / 234, 2) AS percentage,
GROUP_CONCAT(
DISTINCT CONCAT(ia.currency, '/', ba.currency)
ORDER BY ia.currency, ba.currency) AS currency_pairs
FROM fli_payments p
JOIN fli_sales_invoices i ON p.invoice_id = i.invoice_id
JOIN fli_vendor_bills b ON p.bill_id = b.bill_id
JOIN fli_accounts ia ON i.account_id = ia.account_id
JOIN fli_accounts ba ON b.account_id = ba.account_id
WHERE p.invoice_id IS NOT NULL AND p.bill_id IS NOT NULL
GROUP BY currency_relationship;


-- Query 25 — Amount comparison restricted to same-currency documents:
SELECT COUNT(*) AS same_currency_payments,
SUM(p.amount = i.total_amount) AS matches_invoice_amount,
SUM(p.amount = b.amount_due) AS matches_bill_amount,
SUM(p.amount = i.total_amount + b.amount_due) AS matches_combined_amount,
SUM(p.amount <> i.total_amount AND p.amount <> b.amount_due
AND p.amount <> i.total_amount + b.amount_due) AS matches_neither
FROM fli_payments p
JOIN fli_sales_invoices i ON p.invoice_id = i.invoice_id
JOIN fli_vendor_bills b ON p.bill_id = b.bill_id
JOIN fli_accounts ia ON i.account_id = ia.account_id
JOIN fli_accounts ba ON b.account_id = ba.account_id
WHERE p.invoice_id IS NOT NULL AND p.bill_id IS NOT NULL AND ia.currency = ba.currency;


# B. Payment amount quality
-- Query 26 — Missing, zero and negative financial values:
SELECT COUNT(*) AS total_payments,
SUM(amount IS NULL) AS missing_amount,
SUM(amount = 0) AS zero_amount,
SUM(amount < 0) AS negative_amount,
SUM(transaction_fee IS NULL) AS missing_fee,
SUM(transaction_fee = 0) AS zero_fee,
SUM(transaction_fee < 0) AS negative_fee,
SUM(payment_date IS NULL) AS missing_payment_date,
SUM(payment_method IS NULL) AS missing_payment_method
FROM fli_payments;


-- Query 27 — Inspect invalid or unusual payment records:
SELECT * FROM fli_payments
WHERE amount IS NULL OR amount <= 0
OR transaction_fee IS NULL OR transaction_fee < 0
OR payment_date IS NULL OR payment_method IS NULL
ORDER BY payment_id;


# C. Date consistency
-- Query 28 — Payment date versus invoice issue date:
SELECT COUNT(*) AS linked_invoice_payments,
SUM(p.payment_date < i.issue_date) AS payments_before_invoice_issue,
SUM(p.payment_date = i.issue_date) AS payments_on_issue_date,
SUM(p.payment_date > i.issue_date) AS payments_after_invoice_issue,
SUM(i.issue_date IS NULL) AS missing_invoice_issue_date
FROM fli_payments p
JOIN fli_sales_invoices i ON p.invoice_id = i.invoice_id;


-- Query 29 — Payment date versus vendor bill due date:
SELECT COUNT(*) AS linked_bill_payments,
SUM(p.payment_date < b.due_date) AS payments_before_due_date,
SUM(p.payment_date = b.due_date) AS payments_on_due_date,
SUM(p.payment_date > b.due_date) AS payments_after_due_date,
SUM(b.due_date IS NULL) AS missing_due_date
FROM fli_payments p
JOIN fli_vendor_bills b ON p.bill_id = b.bill_id;


# D. Invoice-only payment investigation
-- Query 30 — Invoice-only payment reconciliation profile:
SELECT COUNT(*) AS invoice_count,
SUM(payment_count) AS total_payments,
SUM(payment_total > invoice_amount) AS invoices_with_excess_payments,
SUM(payment_total = invoice_amount) AS exact_amount_matches,
SUM(payment_total < invoice_amount) AS payments_below_invoice_amount
FROM (SELECT i.invoice_id,
i.total_amount AS invoice_amount,
COUNT(p.payment_id) AS payment_count,
SUM(p.amount) AS payment_total
FROM fli_sales_invoices i
JOIN fli_payments p ON i.invoice_id = p.invoice_id
WHERE p.bill_id IS NULL
GROUP BY i.invoice_id, i.total_amount
) x;


-- Query 31 — Identify individual invoice-only discrepancies:
SELECT i.invoice_id, i.account_id,
i.total_amount AS invoice_amount, i.payment_status,
COUNT(p.payment_id) AS payment_count,
ROUND(SUM(p.amount), 2) AS total_payments,
ROUND(i.total_amount - SUM(p.amount), 2) AS provisional_difference
FROM fli_sales_invoices i
JOIN fli_payments p ON i.invoice_id = p.invoice_id
WHERE p.bill_id IS NULL
GROUP BY i.invoice_id, i.account_id, i.total_amount, i.payment_status
ORDER BY provisional_difference DESC;


# E. Vendor bill-only payment investigation
-- Query 32 — Vendor bill-only payment reconciliation profile:
SELECT COUNT(*) AS bill_count,
SUM(payment_count) AS total_payments,
SUM(payment_total > bill_amount) AS bills_with_excess_payments,
SUM(payment_total = bill_amount) AS exact_amount_matches,
SUM(payment_total < bill_amount) AS payments_below_bill_amount
FROM (SELECT b.bill_id,
b.amount_due AS bill_amount,
COUNT(p.payment_id) AS payment_count,
SUM(p.amount) AS payment_total
FROM fli_vendor_bills b
JOIN fli_payments p ON b.bill_id = p.bill_id
WHERE p.invoice_id IS NULL
GROUP BY b.bill_id, b.amount_due
) x;


-- Query 33 — Identify individual vendor bill-only discrepancies:
SELECT b.bill_id, b.account_id,
b.amount_due, b.payment_status,
COUNT(p.payment_id) AS payment_count,
ROUND(SUM(p.amount), 2) AS total_payments,
ROUND(b.amount_due - SUM(p.amount), 2) AS provisional_difference
FROM fli_vendor_bills b
JOIN fli_payments p ON b.bill_id = p.bill_id
WHERE p.invoice_id IS NULL
GROUP BY b.bill_id, b.account_id, b.amount_due, b.payment_status
ORDER BY provisional_difference DESC;


# F. Multiple payments against the same document
-- Query 34 — Repeated invoice and bill references:
WITH invoice_usage AS (SELECT invoice_id,
COUNT(*) AS payment_count,
SUM(amount) AS total_paid
FROM fli_payments
WHERE invoice_id IS NOT NULL
GROUP BY invoice_id
),
bill_usage AS (SELECT bill_id,
COUNT(*) AS payment_count,
SUM(amount) AS total_paid
FROM fli_payments
WHERE bill_id IS NOT NULL
GROUP BY bill_id
)
SELECT 'Invoice' AS document_type,
COUNT(*) AS documents_with_multiple_payments,
SUM(payment_count) AS associated_payments
FROM invoice_usage
WHERE payment_count > 1
UNION ALL
SELECT 'Vendor Bill',
COUNT(*),
SUM(payment_count)
FROM bill_usage
WHERE payment_count > 1;


-- Query 35 — Inspect repeated invoice references:
SELECT invoice_id,
COUNT(*) AS payment_count,
ROUND(SUM(amount), 2) AS total_payment_amount,
MIN(payment_date) AS first_payment_date,
MAX(payment_date) AS last_payment_date
FROM fli_payments
WHERE invoice_id IS NOT NULL
GROUP BY invoice_id
HAVING COUNT(*) > 1
ORDER BY payment_count DESC;


-- Query 36 — Inspect repeated vendor bill references:
SELECT bill_id,
COUNT(*) AS payment_count,
ROUND(SUM(amount), 2) AS total_payment_amount,
MIN(payment_date) AS first_payment_date,
MAX(payment_date) AS last_payment_date
FROM fli_payments
WHERE bill_id IS NOT NULL
GROUP BY bill_id
HAVING COUNT(*) > 1
ORDER BY payment_count DESC;


# G. Final fee and payment classification
-- Query 37 — Fee impact by payment reference type:
SELECT CASE
WHEN invoice_id IS NOT NULL AND bill_id IS NOT NULL THEN 'Both references'
WHEN invoice_id IS NOT NULL THEN 'Invoice only'
WHEN bill_id IS NOT NULL THEN 'Bill only'
ELSE 'Neither reference'
END AS reference_type,
COUNT(*) AS payment_count,
ROUND(SUM(amount), 2) AS total_amount,
ROUND(SUM(transaction_fee), 2) AS total_fees,
SUM(transaction_fee > amount) AS fee_exceeds_payment,
ROUND(SUM(transaction_fee) /NULLIF(SUM(amount), 0) * 100, 2) AS fee_percentage
FROM fli_payments
GROUP BY reference_type
ORDER BY payment_count DESC;


-- Query 38 — Payment distribution by year and method:
SELECT YEAR(payment_date) AS payment_year, payment_method,
COUNT(*) AS payment_count,
ROUND(SUM(amount), 2) AS payment_amount,
ROUND(SUM(transaction_fee), 2) AS total_fees,
ROUND(AVG(transaction_fee), 2) AS average_fee
FROM fli_payments
GROUP BY YEAR(payment_date), payment_method
ORDER BY payment_year, payment_method;


# Final targeted SQL checks for fli_payments
-- Query 39 — Invoice chronology exceptions by reference type:
SELECT CASE
WHEN p.bill_id IS NOT NULL THEN 'Both references'
ELSE 'Invoice only'
END AS reference_type,
COUNT(*) AS payments_before_invoice_issue,
MIN(p.payment_date) AS earliest_payment_date,
MAX(i.issue_date) AS latest_invoice_issue_date
FROM fli_payments p
JOIN fli_sales_invoices i ON p.invoice_id = i.invoice_id
WHERE p.payment_date < i.issue_date
GROUP BY reference_type;


-- Query 40 — Inspect individual chronology exceptions:
SELECT p.payment_id, p.invoice_id, 
p.bill_id, p.payment_date, i.issue_date,
DATEDIFF(i.issue_date, p.payment_date) AS days_before_invoice, 
p.amount, p.payment_method
FROM fli_payments p
JOIN fli_sales_invoices i ON p.invoice_id = i.invoice_id
WHERE p.payment_date < i.issue_date
ORDER BY days_before_invoice DESC
LIMIT 50;


-- Query 41 — Repeated invoice references and payment status:
SELECT i.invoice_id, i.issue_date,
i.total_amount, i.payment_status,
COUNT(p.payment_id) AS payment_count,
MIN(p.payment_date) AS first_payment_date,
MAX(p.payment_date) AS last_payment_date,
SUM(p.payment_date < i.issue_date) AS payments_before_issue_date
FROM fli_sales_invoices i
JOIN fli_payments p ON i.invoice_id = p.invoice_id
GROUP BY i.invoice_id, i.issue_date,
i.total_amount, i.payment_status
HAVING COUNT(p.payment_id) > 1
ORDER BY payment_count DESC;


-- Query 42 — Repeated vendor bill references and payment status:
SELECT b.bill_id, b.due_date,
b.amount_due, b.payment_status,
COUNT(p.payment_id) AS payment_count,
MIN(p.payment_date) AS first_payment_date,
MAX(p.payment_date) AS last_payment_date,
SUM(p.payment_date > b.due_date) AS payments_after_due_date
FROM fli_vendor_bills b
JOIN fli_payments p ON b.bill_id = p.bill_id
GROUP BY b.bill_id, b.due_date,
b.amount_due, b.payment_status
HAVING COUNT(p.payment_id) > 1
ORDER BY payment_count DESC;
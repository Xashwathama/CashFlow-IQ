----------- Financial Ledger AP Investigation ------------

# Phase 1 — Basic structure and data quality
-- Query 1 — Vendor bill table structure:
DESCRIBE fli_vendor_bills;


-- Query 2 — Overall vendor bill profile:
SELECT COUNT(*) AS total_bills,
COUNT(DISTINCT bill_id) AS unique_bill_ids,
COUNT(DISTINCT account_id) AS unique_accounts,
SUM(amount_due) AS total_amount_due,
AVG(amount_due) AS average_bill_amount,
MIN(amount_due) AS minimum_bill_amount,
MAX(amount_due) AS maximum_bill_amount,
MIN(due_date) AS earliest_due_date,
MAX(due_date) AS latest_due_date
FROM fli_vendor_bills;


-- Query 3 — Missing, zero, and negative values:
SELECT
SUM(bill_id IS NULL) AS missing_bill_id,
SUM(account_id IS NULL) AS missing_account_id,
SUM(amount_due IS NULL) AS missing_amount,
SUM(amount_due = 0) AS zero_amount,
SUM(amount_due < 0) AS negative_amount,
SUM(due_date IS NULL) AS missing_due_date,
SUM(payment_status IS NULL) AS missing_payment_status,
SUM(TRIM(payment_status) = '') AS blank_payment_status
FROM fli_vendor_bills;


-- Query 4 — Duplicate bill IDs:
SELECT bill_id,
COUNT(*) AS occurrence_count
FROM fli_vendor_bills
GROUP BY bill_id
HAVING COUNT(*) > 1
ORDER BY occurrence_count DESC;


-- Query 5 — Payment status distribution:
SELECT payment_status,
COUNT(*) AS bill_count,
ROUND(SUM(amount_due), 2) AS total_amount_due,
ROUND(AVG(amount_due), 2) AS average_amount_due,
ROUND(COUNT(*) * 100.0 / (SELECT COUNT(*) FROM fli_vendor_bills), 2) AS percentage_of_bills
FROM fli_vendor_bills
GROUP BY payment_status
ORDER BY bill_count DESC;


-- Query 6 — Negative, zero, and unusually large bills:
SELECT bill_id, account_id, amount_due, due_date, payment_status
FROM fli_vendor_bills
WHERE amount_due <= 0 OR amount_due >= (
SELECT AVG(amount_due) + 3 * STDDEV_POP(amount_due)
FROM fli_vendor_bills)
ORDER BY amount_due;


# Phase 2 — Account relationship validation
-- Query 7 — Check unmatched account references:
SELECT COUNT(*) AS total_bills,
SUM(b.account_id IS NULL) AS missing_account_references,
SUM(b.account_id IS NOT NULL
AND a.account_id IS NULL) AS unmatched_account_references
FROM fli_vendor_bills b
LEFT JOIN fli_accounts a ON b.account_id = a.account_id;


-- Query 8 — Vendor bill distribution by account type and currency:
SELECT a.account_type, a.currency,
COUNT(b.bill_id) AS bill_count,
ROUND(SUM(b.amount_due), 2) AS total_amount_due,
ROUND(AVG(b.amount_due), 2) AS average_bill_amount
FROM fli_vendor_bills b
LEFT JOIN fli_accounts a ON b.account_id = a.account_id
GROUP BY a.account_type, a.currency
ORDER BY bill_count DESC;


-- Query 9 — Account-level payable concentration
SELECT a.account_id, a.account_name, a.account_type, a.currency,
COUNT(b.bill_id) AS bill_count,
ROUND(SUM(b.amount_due), 2) AS total_bill_amount,
ROUND(AVG(b.amount_due), 2) AS average_bill_amount,
SUM(b.payment_status = 'paid') AS paid_bills,
SUM(b.payment_status = 'pending') AS pending_bills,
SUM(b.payment_status = 'overdue') AS overdue_bills
FROM fli_vendor_bills b
LEFT JOIN fli_accounts a ON b.account_id = a.account_id
GROUP BY a.account_id, a.account_name, a.account_type, a.currency
ORDER BY total_bill_amount DESC;


-- Query 10 — Inspect account and currency details:
SELECT b.bill_id, b.account_id, a.account_name, a.account_type,
a.currency, b.amount_due, b.due_date, b.payment_status
FROM fli_vendor_bills b
LEFT JOIN fli_accounts a ON b.account_id = a.account_id
ORDER BY b.bill_id
LIMIT 50;


# Phase 3 — Payment relationship and reconciliation
-- Query 11 — Overall payment-reference profile:
SELECT COUNT(*) AS total_payments,
SUM(bill_id IS NOT NULL) AS bill_linked_payments,
SUM(bill_id IS NULL) AS payments_without_bill_reference,
COUNT(DISTINCT bill_id) AS unique_bill_references
FROM fli_payments;


-- Query 12 — Unmatched vendor bill references in payments:
SELECT COUNT(*) AS total_bill_linked_payments,
SUM(b.bill_id IS NULL) AS unmatched_bill_references
FROM fli_payments p
LEFT JOIN fli_vendor_bills b ON p.bill_id = b.bill_id
WHERE p.bill_id IS NOT NULL;


-- Query 13 — Vendor bill payment coverage:
SELECT COUNT(*) AS total_bills,
SUM(CASE WHEN p.bill_id IS NULL THEN 1 ELSE 0 END) AS bills_without_payments,
SUM(CASE WHEN p.bill_id IS NOT NULL THEN 1 ELSE 0 END) AS bills_with_payments
FROM fli_vendor_bills b
LEFT JOIN (SELECT DISTINCT bill_id
FROM fli_payments
WHERE bill_id IS NOT NULL
) p ON b.bill_id = p.bill_id;


-- Query 14 — Payment count and amount by bill:
SELECT b.bill_id, b.account_id, b.amount_due, b.payment_status,
COUNT(p.payment_id) AS payment_count,
ROUND(COALESCE(SUM(p.amount), 0), 2) AS total_payment_amount,
ROUND(b.amount_due - COALESCE(SUM(p.amount), 0), 2) AS provisional_difference,
MIN(p.payment_date) AS first_payment_date,
MAX(p.payment_date) AS last_payment_date
FROM fli_vendor_bills b
LEFT JOIN fli_payments p ON b.bill_id = p.bill_id
GROUP BY b.bill_id, b.account_id, b.amount_due, b.payment_status
ORDER BY b.bill_id;


-- Query 15 — Bill payment reconciliation summary:
SELECT COUNT(*) AS total_bills,
SUM(payment_count = 0) AS bills_without_payments,
SUM(payment_count > 0) AS bills_with_payments,
SUM(provisional_difference = 0) AS exact_amount_matches,
SUM(provisional_difference > 0) AS payments_below_bill_amount,
SUM(provisional_difference < 0) AS payments_above_bill_amount,
ROUND(SUM(amount_due), 2) AS total_bill_amount,
ROUND(SUM(total_payment_amount), 2) AS total_linked_payment_amount,
ROUND(SUM(provisional_difference), 2) AS total_provisional_difference
FROM (SELECT b.bill_id, b.amount_due,
COUNT(p.payment_id) AS payment_count,
COALESCE(SUM(p.amount), 0) AS total_payment_amount,
b.amount_due - COALESCE(SUM(p.amount), 0) AS provisional_difference
FROM fli_vendor_bills b
LEFT JOIN fli_payments p ON b.bill_id = p.bill_id
GROUP BY b.bill_id, b.amount_due
) x;


-- Query 16 — Bills with apparent excess payments:
SELECT b.bill_id, b.account_id, b.amount_due, b.payment_status,
COUNT(p.payment_id) AS payment_count,
ROUND(SUM(p.amount), 2) AS total_payment_amount,
ROUND(SUM(p.amount) - b.amount_due, 2) AS apparent_excess
FROM fli_vendor_bills b
JOIN fli_payments p ON b.bill_id = p.bill_id
GROUP BY b.bill_id, b.account_id, b.amount_due, b.payment_status
HAVING SUM(p.amount) > b.amount_due
ORDER BY apparent_excess DESC;


-- Query 17 — Bills with payments below bill amount:
SELECT b.bill_id, b.account_id, b.amount_due, b.payment_status,
COUNT(p.payment_id) AS payment_count,
ROUND(SUM(p.amount), 2) AS total_payment_amount,
ROUND(b.amount_due - SUM(p.amount), 2) AS apparent_remaining
FROM fli_vendor_bills b
JOIN fli_payments p ON b.bill_id = p.bill_id
GROUP BY b.bill_id, b.account_id, b.amount_due, b.payment_status
HAVING SUM(p.amount) < b.amount_due
ORDER BY apparent_remaining DESC;


-- Query 18 — Payment reference types and bill payment amounts:
SELECT CASE
WHEN p.invoice_id IS NOT NULL AND p.bill_id IS NOT NULL THEN 'Both references'
WHEN p.invoice_id IS NULL AND p.bill_id IS NOT NULL THEN 'Bill only'
END AS reference_type,
COUNT(*) AS payment_count,
COUNT(DISTINCT p.bill_id) AS distinct_bills,
ROUND(SUM(p.amount), 2) AS total_payment_amount,
ROUND(AVG(p.amount), 2) AS average_payment_amount,
ROUND(SUM(p.transaction_fee), 2) AS total_transaction_fees
FROM fli_payments p
WHERE p.bill_id IS NOT NULL
GROUP BY reference_type;


-- Query 19 — Both-reference payments: account comparison:
SELECT COUNT(*) AS both_reference_payments,
SUM(b.account_id = i.account_id) AS same_account,
SUM(b.account_id <> i.account_id) AS different_account,
SUM(b.account_id IS NULL OR i.account_id IS NULL) AS missing_account_information
FROM fli_payments p
JOIN fli_vendor_bills b ON p.bill_id = b.bill_id
JOIN fli_sales_invoices i ON p.invoice_id = i.invoice_id
WHERE p.invoice_id IS NOT NULL AND p.bill_id IS NOT NULL;


-- Query 20 — Inspect cross-account payment references:
SELECT p.payment_id, p.invoice_id, 
p.bill_id, p.amount, p.payment_date,
i.account_id AS invoice_account_id,
ia.account_name AS invoice_account_name,
ia.currency AS invoice_currency,
b.account_id AS bill_account_id,
ba.account_name AS bill_account_name,
ba.currency AS bill_currency
FROM fli_payments p
JOIN fli_sales_invoices i ON p.invoice_id = i.invoice_id
JOIN fli_vendor_bills b ON p.bill_id = b.bill_id
LEFT JOIN fli_accounts ia ON i.account_id = ia.account_id
LEFT JOIN fli_accounts ba ON b.account_id = ba.account_id
WHERE i.account_id <> b.account_id
ORDER BY p.payment_id
LIMIT 50;


# Phase 4 — Date and payment-status validation
-- Query 21 — Bill due-date distribution:
SELECT YEAR(due_date) AS due_year,
MONTH(due_date) AS due_month,
COUNT(*) AS bill_count,
ROUND(SUM(amount_due), 2) AS total_bill_amount,
ROUND(AVG(amount_due), 2) AS average_bill_amount
FROM fli_vendor_bills
WHERE due_date IS NOT NULL
GROUP BY YEAR(due_date), MONTH(due_date)
ORDER BY due_year, due_month;


-- Query 22 — Payment timing against bill due date
SELECT CASE
WHEN p.payment_date < b.due_date THEN 'Before due date'
WHEN p.payment_date = b.due_date THEN 'On due date'
WHEN p.payment_date > b.due_date THEN 'After due date'
ELSE 'Unknown'
END AS payment_timing,
COUNT(*) AS payment_count,
COUNT(DISTINCT b.bill_id) AS distinct_bills,
ROUND(SUM(p.amount), 2) AS total_payment_amount,
AVG(DATEDIFF(p.payment_date, b.due_date)) AS average_days_from_due_date
FROM fli_payments p
JOIN fli_vendor_bills b ON p.bill_id = b.bill_id
GROUP BY payment_timing
ORDER BY payment_count DESC;


-- Query 23 — Individual late payment records
SELECT p.payment_id, p.bill_id, b.account_id, b.due_date, p.payment_date,
DATEDIFF(p.payment_date, b.due_date) AS days_after_due_date,
b.amount_due, p.amount AS payment_amount, b.payment_status
FROM fli_payments p
JOIN fli_vendor_bills b ON p.bill_id = b.bill_id
WHERE p.payment_date > b.due_date
ORDER BY days_after_due_date DESC
LIMIT 50;


-- Query 24 — Bills with payments before due date
SELECT COUNT(*) AS early_payment_count,
COUNT(DISTINCT b.bill_id) AS bills_with_early_payments,
ROUND(SUM(p.amount), 2) AS early_payment_amount,
ROUND(AVG(DATEDIFF(b.due_date, p.payment_date)), 2) AS average_days_early,
MAX(DATEDIFF(b.due_date, p.payment_date)) AS maximum_days_early
FROM fli_payments p
JOIN fli_vendor_bills b ON p.bill_id = b.bill_id
WHERE p.payment_date < b.due_date;


-- Query 25 — Bill status versus linked payment existence
SELECT b.payment_status,
CASE
WHEN COUNT(p.payment_id) = 0 THEN 'No linked payments'
ELSE 'Has linked payments'
END AS payment_existence,
COUNT(DISTINCT b.bill_id) AS bill_count,
ROUND(SUM(b.amount_due), 2) AS total_bill_amount,
ROUND(COALESCE(SUM(p.amount), 0), 2) AS total_linked_payment_amount
FROM fli_vendor_bills b
LEFT JOIN fli_payments p ON b.bill_id = p.bill_id
GROUP BY b.payment_status , payment_existence
ORDER BY b.payment_status , payment_existence;


-- Query 26 — Paid bills with no linked payments
SELECT b.bill_id, b.account_id, b.amount_due, b.due_date, b.payment_status
FROM fli_vendor_bills b
LEFT JOIN fli_payments p ON b.bill_id = p.bill_id
WHERE b.payment_status = 'paid'
GROUP BY b.bill_id, b.account_id, b.amount_due, b.due_date, b.payment_status
HAVING COUNT(p.payment_id) = 0
ORDER BY b.bill_id;


-- Query 27 — Pending or overdue bills with linked payments
SELECT b.bill_id, b.account_id, b.amount_due, b.due_date, b.payment_status,
COUNT(p.payment_id) AS payment_count,
ROUND(SUM(p.amount), 2) AS linked_payment_amount,
MIN(p.payment_date) AS first_payment_date,
MAX(p.payment_date) AS last_payment_date
FROM fli_vendor_bills b
JOIN fli_payments p ON b.bill_id = p.bill_id
WHERE b.payment_status IN ('pending', 'overdue')
GROUP BY b.bill_id, b.account_id, b.amount_due, b.due_date, b.payment_status
ORDER BY b.payment_status, b.bill_id;


# Phase 5 — Multiple payments and unusual patterns
-- Query 28 — Multiple payments per bill
SELECT b.bill_id, b.account_id, b.amount_due, b.due_date, b.payment_status,
COUNT(p.payment_id) AS payment_count,
ROUND(SUM(p.amount), 2) AS total_payment_amount,
MIN(p.payment_date) AS first_payment_date,
MAX(p.payment_date) AS last_payment_date,
DATEDIFF(MAX(p.payment_date),
MIN(p.payment_date)) AS payment_span_days
FROM fli_vendor_bills b
JOIN fli_payments p ON b.bill_id = p.bill_id
GROUP BY b.bill_id, b.account_id, b.amount_due, b.due_date, b.payment_status
HAVING COUNT(p.payment_id) > 1
ORDER BY payment_count DESC, payment_span_days DESC;


-- Query 29 — Payment method distribution for vendor bills
SELECT p.payment_method,
COUNT(*) AS payment_count,
COUNT(DISTINCT p.bill_id) AS distinct_bills,
ROUND(SUM(p.amount), 2) AS total_payment_amount,
ROUND(AVG(p.amount), 2) AS average_payment_amount,
ROUND(SUM(p.transaction_fee), 2) AS total_transaction_fees,
SUM(p.transaction_fee > p.amount) AS fee_exceeds_payment
FROM fli_payments p
WHERE p.bill_id IS NOT NULL
GROUP BY p.payment_method
ORDER BY payment_count DESC;


-- Query 30 — Transaction fee anomalies for bill-linked payments
SELECT p.payment_id, p.bill_id, b.amount_due, p.amount, p.transaction_fee,
ROUND( p.transaction_fee / NULLIF(p.amount, 0) * 100, 2) AS fee_percentage, 
p.payment_method, p.payment_date
FROM fli_payments p
JOIN fli_vendor_bills b ON p.bill_id = b.bill_id
WHERE p.transaction_fee > p.amount OR p.transaction_fee / NULLIF(p.amount, 0) > 0.10
ORDER BY fee_percentage DESC;


-- Query 31 — Bill amount and payment amount distribution by year
SELECT YEAR(b.due_date) AS due_year,
COUNT(DISTINCT b.bill_id) AS bill_count,
ROUND(SUM(b.amount_due), 2) AS total_bill_amount,
COUNT(DISTINCT p.payment_id) AS payment_count,
ROUND(SUM(p.amount), 2) AS total_payment_amount
FROM fli_vendor_bills b
LEFT JOIN fli_payments p ON b.bill_id = p.bill_id
GROUP BY YEAR(b.due_date)
ORDER BY due_year;


# Phase 6 — Final AP validation summary
-- Query 32 — Consolidated vendor bill and payment summary
SELECT COUNT(*) AS total_bills,
SUM(payment_count = 0) AS bills_without_payments,
SUM(payment_count = 1) AS bills_with_one_payment,
SUM(payment_count > 1) AS bills_with_multiple_payments,
SUM(payment_status = 'paid') AS paid_bills,
SUM(payment_status = 'pending') AS pending_bills,
SUM(payment_status = 'overdue') AS overdue_bills,
ROUND(SUM(amount_due), 2) AS total_bill_amount,
ROUND(SUM(total_payment_amount), 2) AS total_linked_payment_amount,
ROUND(SUM(provisional_difference), 2) AS total_provisional_difference,
SUM(provisional_difference < 0) AS bills_with_apparent_excess_payments,
SUM(provisional_difference = 0) AS bills_with_exact_payment_matches,
SUM(provisional_difference > 0) AS bills_with_apparent_remaining_amount
FROM ( SELECT b.bill_id, b.amount_due, b.payment_status,
COUNT(p.payment_id) AS payment_count,
COALESCE(SUM(p.amount), 0) AS total_payment_amount,
b.amount_due - COALESCE(SUM(p.amount), 0) AS provisional_difference
FROM fli_vendor_bills b
LEFT JOIN fli_payments p ON b.bill_id = p.bill_id
GROUP BY b.bill_id, b.amount_due, b.payment_status
) AS bill_summary;


-- Query 33 — Final exception list
SELECT b.bill_id, b.account_id, b.amount_due, b.due_date, b.payment_status,
COUNT(p.payment_id) AS payment_count,
ROUND(COALESCE(SUM(p.amount), 0), 2) AS total_payment_amount,
ROUND(b.amount_due - COALESCE(SUM(p.amount), 0), 2) AS provisional_difference,
CASE
WHEN COUNT(p.payment_id) = 0 AND b.payment_status = 'paid'
THEN 'Paid but no linked payment'
WHEN COUNT(p.payment_id) > 0 AND b.payment_status = 'pending'
THEN 'Pending but has linked payment'
WHEN COUNT(p.payment_id) > 0 AND b.payment_status = 'overdue'
THEN 'Overdue but has linked payment'
WHEN SUM(p.amount) > b.amount_due THEN 'Apparent excess payment'
WHEN SUM(p.amount) < b.amount_due AND COUNT(p.payment_id) > 0 
THEN 'Apparent partial payment'
ELSE 'Review'
END AS exception_type
FROM fli_vendor_bills b
LEFT JOIN fli_payments p ON b.bill_id = p.bill_id
GROUP BY b.bill_id, b.account_id, b.amount_due, b.due_date, b.payment_status
HAVING(COUNT(p.payment_id) = 0 AND b.payment_status = 'paid')
OR (COUNT(p.payment_id) > 0 AND b.payment_status = 'pending')
OR (COUNT(p.payment_id) > 0 AND b.payment_status = 'overdue')
OR (COUNT(p.payment_id) > 0 AND SUM(p.amount) <> b.amount_due)
ORDER BY b.bill_id;

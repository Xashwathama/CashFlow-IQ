-------- Complete fli_vendor_bills financial investigation ----------
-- Query 1 — Check payments linked to both invoices and bills
SELECT p.payment_id, p.invoice_id, p.bill_id, p.amount,
i.account_id AS invoice_account_id,
b.account_id AS bill_account_id,
CASE WHEN i.account_id = b.account_id THEN 'SAME ACCOUNT'
WHEN i.account_id <> b.account_id THEN 'ACCOUNT MISMATCH'
ELSE 'MISSING ACCOUNT'
END AS account_check
FROM fli_payments p
LEFT JOIN fli_sales_invoices i ON p.invoice_id = i.invoice_id
LEFT JOIN fli_vendor_bills b ON p.bill_id = b.bill_id
WHERE p.invoice_id IS NOT NULL AND p.bill_id IS NOT NULL
ORDER BY account_check, p.payment_id;


-- Query 2 — Correct bill-level payment reconciliation
SELECT b.bill_id, b.account_id, a.currency, b.amount_due, b.payment_status,
COALESCE(p.payment_count, 0) AS payment_count,
COALESCE(p.total_paid, 0) AS total_paid,
ROUND(b.amount_due - COALESCE(p.total_paid, 0), 2) AS remaining_amount,
CASE WHEN COALESCE(p.payment_count, 0) = 0 THEN 'NO PAYMENT'
WHEN COALESCE(p.total_paid, 0) < b.amount_due THEN 'UNDERPAID'
WHEN COALESCE(p.total_paid, 0) > b.amount_due THEN 'EXCESS PAYMENT'
ELSE 'EXACT MATCH'
END AS reconciliation_status
FROM fli_vendor_bills b
LEFT JOIN fli_accounts a ON b.account_id = a.account_id
LEFT JOIN (SELECT bill_id,
COUNT(*) AS payment_count,
SUM(amount) AS total_paid
FROM fli_payments
WHERE bill_id IS NOT NULL
GROUP BY bill_id
) p ON b.bill_id = p.bill_id
ORDER BY reconciliation_status, b.bill_id;


-- Query 3 — Investigate transaction-fee anomalies
SELECT payment_method,
COUNT(*) AS payment_count,
ROUND(SUM(amount), 2) AS total_payment_amount,
ROUND(SUM(transaction_fee), 2) AS total_transaction_fees,
ROUND(AVG(transaction_fee), 2) AS average_fee,
ROUND(SUM(transaction_fee) / NULLIF(SUM(amount), 0) * 100, 2) AS fee_percentage
FROM fli_payments
GROUP BY payment_method
ORDER BY fee_percentage DESC;


-- Query 4 — Identify extreme individual transaction fees
SELECT payment_id, bill_id, invoice_id, amount, transaction_fee,
ROUND(transaction_fee / NULLIF(amount, 0) * 100, 2) AS fee_percentage,
payment_method, payment_date
FROM fli_payments
WHERE transaction_fee / NULLIF(amount, 0) * 100 > 5
ORDER BY fee_percentage DESC;


------------------------------------------------------------------------------------------------
----- Step 1 — Bill-level payment reconciliation ------
USE cashflow_iq;

-- AP Reconciliation: one row per vendor bill
WITH payment_summary AS (SELECT bill_id,
COUNT(payment_id) AS payment_count,
SUM(amount) AS total_paid,
SUM(transaction_fee) AS total_transaction_fee
FROM fli_payments
WHERE bill_id IS NOT NULL
GROUP BY bill_id)
SELECT b.bill_id, b.account_id, a.currency, b.amount_due,
COALESCE(p.total_paid, 0) AS total_paid,
COALESCE(p.payment_count, 0) AS payment_count,
COALESCE(p.total_transaction_fee, 0) AS total_transaction_fee, b.payment_status,
ROUND(b.amount_due - COALESCE(p.total_paid, 0), 2) AS remaining_amount,
CASE WHEN p.bill_id IS NULL THEN 'NO PAYMENT'
WHEN p.total_paid < b.amount_due THEN 'PARTIALLY PAID'
WHEN p.total_paid = b.amount_due THEN 'EXACTLY PAID'
WHEN p.total_paid > b.amount_due THEN 'EXCESS PAYMENT'
END AS reconciliation_status
FROM fli_vendor_bills b
LEFT JOIN payment_summary p ON b.bill_id = p.bill_id
LEFT JOIN fli_accounts a ON b.account_id = a.account_id
ORDER BY b.bill_id;


----- Step 2 — Summarize reconciliation exceptions -----
WITH payment_summary AS (SELECT bill_id,
SUM(amount) AS total_paid
FROM fli_payments
WHERE bill_id IS NOT NULL
GROUP BY bill_id),
reconciliation AS (SELECT b.bill_id, b.amount_due,
COALESCE(p.total_paid, 0) AS total_paid, b.payment_status,
CASE WHEN p.bill_id IS NULL THEN 'NO PAYMENT'
WHEN p.total_paid < b.amount_due THEN 'PARTIALLY PAID'
WHEN p.total_paid = b.amount_due THEN 'EXACTLY PAID'
WHEN p.total_paid > b.amount_due THEN 'EXCESS PAYMENT'
END AS reconciliation_status
FROM fli_vendor_bills b
LEFT JOIN payment_summary p ON b.bill_id = p.bill_id)
SELECT reconciliation_status, payment_status,
COUNT(*) AS bill_count,
ROUND(SUM(amount_due), 2) AS total_bill_amount,
ROUND(SUM(total_paid), 2) AS total_paid_amount
FROM reconciliation
GROUP BY reconciliation_status, payment_status
ORDER BY reconciliation_status, payment_status;


----- Step 3 — Identify status mismatches -----
WITH payment_summary AS (SELECT bill_id,
SUM(amount) AS total_paid
FROM fli_payments
WHERE bill_id IS NOT NULL
GROUP BY bill_id)
SELECT b.bill_id, b.payment_status, b.amount_due,
COALESCE(p.total_paid, 0) AS total_paid,
CASE WHEN LOWER(b.payment_status) = 'paid'
AND COALESCE(p.total_paid, 0) = 0 THEN 'PAID STATUS WITHOUT PAYMENT'
WHEN LOWER(b.payment_status) IN ('pending', 'overdue')
AND COALESCE(p.total_paid, 0) >= b.amount_due THEN 'UNPAID STATUS BUT FULLY PAID'
WHEN LOWER(b.payment_status) = 'paid' AND COALESCE(p.total_paid, 0) < b.amount_due
AND COALESCE(p.total_paid, 0) > 0 THEN 'PAID STATUS BUT PARTIAL PAYMENT'
ELSE 'NO MISMATCH'
END AS status_check
FROM fli_vendor_bills b
LEFT JOIN payment_summary p ON b.bill_id = p.bill_id
WHERE
(LOWER(b.payment_status) = 'paid'
AND COALESCE(p.total_paid, 0) < b.amount_due)
OR
(LOWER(b.payment_status) IN ('pending', 'overdue') 
AND COALESCE(p.total_paid, 0) >= b.amount_due)
ORDER BY b.bill_id;


----- Step 4 — Check transaction fee anomalies -----
SELECT COUNT(*) AS total_payments,
SUM(transaction_fee < 0) AS negative_fee_count,
SUM(transaction_fee = 0) AS zero_fee_count,
ROUND(MIN(transaction_fee), 2) AS minimum_fee,
ROUND(MAX(transaction_fee), 2) AS maximum_fee,
ROUND(AVG(transaction_fee), 2) AS average_fee,
ROUND(SUM(transaction_fee), 2) AS total_fees
FROM fli_payments;

#identifying unusually high fees:
SELECT payment_id, bill_id, amount, transaction_fee,
ROUND(transaction_fee / NULLIF(amount, 0) * 100, 2) AS fee_percentage
FROM fli_payments
WHERE transaction_fee < 0 OR transaction_fee > 0.05 * amount
ORDER BY fee_percentage DESC;


------------------------------------------------------------------------------------------------
----- Validate payment reference integrity -----
-- Query 1 — Payment reference distribution
SELECT CASE 
WHEN invoice_id IS NOT NULL AND bill_id IS NOT NULL THEN 'BOTH INVOICE AND BILL'
WHEN invoice_id IS NOT NULL AND bill_id IS NULL THEN 'INVOICE ONLY'
WHEN invoice_id IS NULL AND bill_id IS NOT NULL THEN 'BILL ONLY'
ELSE 'NEITHER'
END AS reference_type,
COUNT(*) AS payment_count,
ROUND(SUM(amount), 2) AS total_payment_amount,
ROUND(AVG(amount), 2) AS average_payment_amount,
ROUND(SUM(transaction_fee), 2) AS total_fees
FROM fli_payments
GROUP BY reference_type
ORDER BY payment_count DESC;


-- Query 2 — Inspect payments linked to both invoices and bills
SELECT p.payment_id, p.invoice_id, p.bill_id, p.amount, 
p.transaction_fee, b.amount_due, b.payment_status,
ROUND(p.amount - b.amount_due, 2) AS difference
FROM fli_payments p
LEFT JOIN fli_vendor_bills b ON p.bill_id = b.bill_id
WHERE p.invoice_id IS NOT NULL AND p.bill_id IS NOT NULL
ORDER BY p.payment_id
LIMIT 30;


-- Query 3 — Check payment fees exceeding payment amounts
SELECT COUNT(*) AS total_payments,
SUM(transaction_fee > amount) AS fees_exceeding_payment,
SUM(transaction_fee = amount) AS fees_equal_payment,
SUM(transaction_fee > amount * 0.10) AS fees_above_10_percent,
ROUND(MAX(transaction_fee / NULLIF(amount, 0) * 100), 2) AS maximum_fee_percentage
FROM fli_payments;


# verify reference and fee integrity
-- Query 4 — Inspect invoice table structure
SHOW COLUMNS FROM fli_sales_invoices;


-- Query 5 — Compare fee anomalies by reference type
SELECT CASE
WHEN invoice_id IS NOT NULL AND bill_id IS NOT NULL THEN 'BOTH INVOICE AND BILL'
WHEN invoice_id IS NOT NULL AND bill_id IS NULL THEN 'INVOICE ONLY'
WHEN invoice_id IS NULL AND bill_id IS NOT NULL THEN 'BILL ONLY'
ELSE 'NEITHER'
END AS reference_type,
COUNT(*) AS payment_count,
SUM(transaction_fee > amount) AS fees_exceeding_payment,
SUM(transaction_fee > amount * 0.10) AS fees_above_10_percent,
ROUND(AVG(transaction_fee), 2) AS average_fee,
ROUND(AVG(transaction_fee / NULLIF(amount, 0) * 100), 2) AS average_fee_percentage,
ROUND(MAX(transaction_fee / NULLIF(amount, 0) * 100), 2) AS maximum_fee_percentage
FROM fli_payments
GROUP BY reference_type
ORDER BY payment_count DESC;


-- Query 6 — Investigate the unassigned payment
SELECT * FROM fli_payments
WHERE invoice_id IS NULL AND bill_id IS NULL;


# validate the actual references
-- Query 7 — Check whether payment references exist
SELECT COUNT(*) AS total_payments,
SUM(p.invoice_id IS NOT NULL AND i.invoice_id IS NULL) AS invalid_invoice_references,
SUM(p.bill_id IS NOT NULL AND b.bill_id IS NULL) AS invalid_bill_references,
SUM(p.invoice_id IS NULL AND p.bill_id IS NULL) AS unassigned_payments
FROM fli_payments p
LEFT JOIN fli_sales_invoices i ON p.invoice_id = i.invoice_id
LEFT JOIN fli_vendor_bills b ON p.bill_id = b.bill_id;


-- Query 8 — Check whether dual-linked payments belong to the same account
SELECT CASE
WHEN i.account_id = b.account_id THEN 'SAME ACCOUNT'
WHEN i.account_id <> b.account_id THEN 'DIFFERENT ACCOUNTS'
WHEN i.account_id IS NULL OR b.account_id IS NULL THEN 'MISSING ACCOUNT'
END AS account_match,
COUNT(*) AS payment_count,
ROUND(SUM(p.amount), 2) AS total_payment_amount
FROM fli_payments p
JOIN fli_sales_invoices i ON p.invoice_id = i.invoice_id
JOIN fli_vendor_bills b ON p.bill_id = b.bill_id
WHERE p.invoice_id IS NOT NULL AND p.bill_id IS NOT NULL
GROUP BY account_match
ORDER BY payment_count DESC;


-- Query 9 — Identify the 20 most extreme transaction-fee anomalies
SELECT payment_id, invoice_id, bill_id, amount, transaction_fee,
ROUND(transaction_fee / NULLIF(amount, 0) * 100, 2) AS fee_percentage,
payment_date, payment_method
FROM fli_payments
WHERE transaction_fee > amount * 0.10
ORDER BY fee_percentage DESC
LIMIT 20;


----- Final SQL batch -----
-- Query 10 — Inspect dual-linked payments with different accounts
SELECT p.payment_id, p.invoice_id, p.bill_id, p.amount,
i.account_id AS invoice_account_id, ai.currency AS invoice_currency,
b.account_id AS bill_account_id, ab.currency AS bill_currency, 
i.total_amount AS invoice_total, b.amount_due AS bill_amount, p.payment_date
FROM fli_payments p
JOIN fli_sales_invoices i ON p.invoice_id = i.invoice_id
JOIN fli_vendor_bills b ON p.bill_id = b.bill_id
LEFT JOIN fli_accounts ai ON i.account_id = ai.account_id
LEFT JOIN fli_accounts ab ON b.account_id = ab.account_id
WHERE p.invoice_id IS NOT NULL AND p.bill_id IS NOT NULL AND i.account_id <> b.account_id
ORDER BY p.payment_id
LIMIT 30;
#This gives us the actual account and currency combinations behind the 232 mismatches.


-- Query 11 — Compare AP reconciliation under two scenarios
WITH all_bill_payments AS (SELECT bill_id,
COUNT(*) AS payment_count,
SUM(amount) AS total_paid,
SUM(transaction_fee) AS total_fees
FROM fli_payments
WHERE bill_id IS NOT NULL
GROUP BY bill_id), 
bill_only_payments AS (SELECT bill_id,
COUNT(*) AS payment_count,
SUM(amount) AS total_paid,
SUM(transaction_fee) AS total_fees
FROM fli_payments
WHERE bill_id IS NOT NULL AND invoice_id IS NULL
GROUP BY bill_id)
SELECT a.currency, 'ALL BILL-REFERENCED PAYMENTS' AS payment_basis,
COUNT(*) AS total_bills,
SUM(b.amount_due) AS total_bill_amount,
ROUND(SUM(COALESCE(ap.total_paid, 0)), 2) AS total_paid,
SUM(CASE WHEN COALESCE(ap.total_paid, 0) = 0
THEN 1 ELSE 0 END) AS no_payment_bills,
SUM(CASE WHEN COALESCE(ap.total_paid, 0) > 0 AND ap.total_paid < b.amount_due
THEN 1 ELSE 0 END) AS partially_paid_bills,
SUM(CASE WHEN ap.total_paid = b.amount_due 
THEN 1 ELSE 0 END) AS exactly_paid_bills,
SUM(CASE WHEN ap.total_paid > b.amount_due 
THEN 1 ELSE 0 END) AS excess_payment_bills
FROM fli_vendor_bills b
JOIN fli_accounts a ON b.account_id = a.account_id
LEFT JOIN all_bill_payments ap ON b.bill_id = ap.bill_id
GROUP BY a.currency

UNION ALL

SELECT a.currency,'BILL-ONLY PAYMENTS' AS payment_basis,
COUNT(*) AS total_bills,
SUM(b.amount_due) AS total_bill_amount,
ROUND(SUM(COALESCE(bp.total_paid, 0)), 2) AS total_paid,
SUM(CASE WHEN COALESCE(bp.total_paid, 0) = 0
THEN 1 ELSE 0 END) AS no_payment_bills,
SUM(CASE WHEN COALESCE(bp.total_paid, 0) > 0 AND bp.total_paid < b.amount_due 
THEN 1 ELSE 0 END) AS partially_paid_bills,
SUM(CASE WHEN bp.total_paid = b.amount_due
THEN 1 ELSE 0 END) AS exactly_paid_bills,
SUM(CASE WHEN bp.total_paid > b.amount_due 
THEN 1 ELSE 0 END) AS excess_payment_bills
FROM fli_vendor_bills b
JOIN fli_accounts a ON b.account_id = a.account_id
LEFT JOIN bill_only_payments bp ON b.bill_id = bp.bill_id
GROUP BY a.currency
ORDER BY currency, payment_basis;



-- Query 12 — Compare AR reconciliation under two scenarios 
WITH all_invoice_payments AS (SELECT invoice_id,
COUNT(*) AS payment_count,
SUM(amount) AS total_paid
FROM fli_payments
WHERE invoice_id IS NOT NULL
GROUP BY invoice_id),
invoice_only_payments AS (SELECT invoice_id,
COUNT(*) AS payment_count,
SUM(amount) AS total_paid
FROM fli_payments
WHERE invoice_id IS NOT NULL AND bill_id IS NULL
GROUP BY invoice_id)
SELECT a.currency, 'ALL INVOICE-REFERENCED PAYMENTS' AS payment_basis,
COUNT(*) AS total_invoices,
ROUND(SUM(i.total_amount), 2) AS total_invoice_amount,
ROUND(SUM(COALESCE(ap.total_paid, 0)), 2) AS total_paid,
SUM(CASE WHEN COALESCE(ap.total_paid, 0) = 0 THEN 1 ELSE 0 END) AS unpaid_invoices,
SUM(CASE WHEN COALESCE(ap.total_paid, 0) > 0 AND ap.total_paid < i.total_amount
THEN 1 ELSE 0 END) AS partially_paid_invoices,
SUM(CASE WHEN ap.total_paid = i.total_amount THEN 1 ELSE 0 END) AS exactly_paid_invoices,
SUM(CASE WHEN ap.total_paid > i.total_amount THEN 1 ELSE 0 END) AS overpaid_invoices
FROM fli_sales_invoices i
JOIN fli_accounts a ON i.account_id = a.account_id
LEFT JOIN all_invoice_payments ap ON i.invoice_id = ap.invoice_id
GROUP BY a.currency

UNION ALL

SELECT a.currency, 'INVOICE-ONLY PAYMENTS' AS payment_basis,
COUNT(*) AS total_invoices,
ROUND(SUM(i.total_amount), 2) AS total_invoice_amount,
ROUND(SUM(COALESCE(ip.total_paid, 0)), 2) AS total_paid,
SUM(CASE WHEN COALESCE(ip.total_paid, 0) = 0 THEN 1 ELSE 0 END) AS unpaid_invoices,
SUM(CASE WHEN COALESCE(ip.total_paid, 0) > 0 AND ip.total_paid < i.total_amount
THEN 1 ELSE 0 END) AS partially_paid_invoices,
SUM(CASE WHEN ip.total_paid = i.total_amount THEN 1 ELSE 0 END) AS exactly_paid_invoices,
SUM(CASE WHEN ip.total_paid > i.total_amount THEN 1 ELSE 0 END) AS overpaid_invoices
FROM fli_sales_invoices i
JOIN fli_accounts a ON i.account_id = a.account_id
LEFT JOIN invoice_only_payments ip ON i.invoice_id = ip.invoice_id
GROUP BY a.currency
ORDER BY currency, payment_basis;



-- Query 13 — Produce the detailed AP payment-status exceptions
WITH bill_payments AS (SELECT bill_id,
COUNT(*) AS payment_count,
SUM(amount) AS total_paid
FROM fli_payments
WHERE bill_id IS NOT NULL
GROUP BY bill_id)
SELECT b.bill_id, b.account_id, a.currency, b.amount_due, b.payment_status,
COALESCE(bp.payment_count, 0) AS payment_count,
ROUND(COALESCE(bp.total_paid, 0), 2) AS total_paid,
ROUND(b.amount_due - COALESCE(bp.total_paid, 0), 2) AS remaining_amount,
CASE
WHEN COALESCE(bp.total_paid, 0) = 0 THEN 'NO LINKED PAYMENT'
WHEN bp.total_paid < b.amount_due THEN 'PARTIALLY PAID'
WHEN bp.total_paid = b.amount_due THEN 'EXACTLY PAID'
ELSE 'EXCESS PAYMENT'
END AS reconciliation_status
FROM fli_vendor_bills b
JOIN fli_accounts a ON b.account_id = a.account_id
LEFT JOIN bill_payments bp ON b.bill_id = bp.bill_id
WHERE (b.payment_status = 'paid' AND COALESCE(bp.total_paid, 0) < b.amount_due)
OR (b.payment_status IN ('pending', 'overdue') AND COALESCE(bp.total_paid, 0) >= b.amount_due)
ORDER BY b.bill_id;



-- Query 14 — Analyze transaction fees by payment method and reference type
SELECT payment_method,
CASE WHEN invoice_id IS NOT NULL AND bill_id IS NOT NULL THEN 'BOTH'
WHEN invoice_id IS NOT NULL AND bill_id IS NULL THEN 'INVOICE ONLY'
WHEN invoice_id IS NULL AND bill_id IS NOT NULL THEN 'BILL ONLY'
ELSE 'NEITHER'
END AS reference_type,
COUNT(*) AS payment_count,
SUM(transaction_fee > amount) AS fees_exceeding_payment,
SUM(transaction_fee > amount * 0.10) AS fees_above_10_percent,
ROUND(AVG(transaction_fee), 2) AS average_fee,
ROUND(AVG(transaction_fee / NULLIF(amount, 0) * 100), 2) AS average_fee_percentage,
ROUND(SUM(transaction_fee), 2) AS total_fees
FROM fli_payments
GROUP BY payment_method, reference_type
ORDER BY fees_exceeding_payment DESC, payment_count DESC;



-- Query 15 — Final transaction-fee exception register
SELECT payment_id, invoice_id, bill_id, amount, transaction_fee,
ROUND(transaction_fee / NULLIF(amount, 0) * 100, 2) 
AS fee_percentage, payment_date, payment_method,
CASE WHEN transaction_fee > amount THEN 'FEE EXCEEDS PAYMENT'
WHEN transaction_fee > amount * 0.10 THEN 'FEE ABOVE 10%'
ELSE 'NORMAL'
END AS fee_exception
FROM fli_payments
WHERE transaction_fee > amount * 0.10
ORDER BY fee_percentage DESC
LIMIT 30;
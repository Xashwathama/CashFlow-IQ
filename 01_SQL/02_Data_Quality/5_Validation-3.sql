# Financial Adjustments validation
SELECT * FROM fli_financial_adjustments;
-- Query 1 — Overall adjustment profile:
SELECT COUNT(*) AS total_adjustments,
COUNT(DISTINCT adjustment_id) AS unique_adjustment_ids,
COUNT(DISTINCT account_id) AS unique_accounts,
ROUND(SUM(adjustment_amount), 2) AS net_adjustment_amount,
ROUND(AVG(adjustment_amount), 2) AS average_adjustment_amount,
MIN(adjustment_amount) AS minimum_adjustment_amount,
MAX(adjustment_amount) AS maximum_adjustment_amount
FROM fli_financial_adjustments;


-- Query 2 — Missing and invalid values:
SELECT
SUM(account_id IS NULL) AS missing_account_id,
SUM(adjustment_amount IS NULL) AS missing_adjustment_amount,
SUM(adjustment_amount = 0) AS zero_adjustments,
SUM(adjustment_date IS NULL) AS missing_adjustment_date
FROM fli_financial_adjustments;


-- Query 3 — Adjustment amount distribution:
SELECT COUNT(*) AS total_adjustments,
SUM(adjustment_amount > 0) AS positive_adjustments,
SUM(adjustment_amount < 0) AS negative_adjustments,
SUM(adjustment_amount = 0) AS zero_adjustments,
ROUND(SUM(CASE
WHEN adjustment_amount > 0 THEN adjustment_amount ELSE 0
END), 2) AS positive_amount,
ROUND(SUM(CASE
WHEN adjustment_amount < 0 THEN adjustment_amount ELSE 0
END), 2) AS negative_amount
FROM fli_financial_adjustments;


-- Query 4 — Account reference integrity:
SELECT COUNT(*) AS unmatched_adjustment_accounts
FROM fli_financial_adjustments fa
LEFT JOIN fli_accounts a ON fa.account_id = a.account_id
WHERE a.account_id IS NULL;
#Finding: adjustment amounts are predominantly negative.alter


# Inspect adjustment records.
-- Query 5 — Inspect table structure:
DESCRIBE fli_financial_adjustments;


-- Query 6 — Inspect all adjustment records:
SELECT * FROM fli_financial_adjustments
ORDER BY adjustment_date, adjustment_id;


-- Query 7 — Check adjustment amounts by account:
SELECT account_id,
COUNT(*) AS adjustment_count,
ROUND(SUM(adjustment_amount), 2) AS net_adjustment,
SUM(adjustment_amount > 0) AS positive_count,
SUM(adjustment_amount < 0) AS negative_count
FROM fli_financial_adjustments
GROUP BY account_id
ORDER BY net_adjustment ASC;


-- Query 8 — Check date distribution:
SELECT YEAR(adjustment_date) AS adjustment_year,
COUNT(*) AS adjustment_count,
ROUND(SUM(adjustment_amount), 2) AS net_adjustment_amount,
ROUND(AVG(adjustment_amount), 2) AS average_adjustment
FROM fli_financial_adjustments
GROUP BY YEAR(adjustment_date)
ORDER BY adjustment_year;


-- Query 9 — Negative adjustment concentration:
SELECT COUNT(*) AS total_negative_adjustments,
SUM(adjustment_amount <= -4500) AS adjustments_at_or_below_minus_4500,
ROUND(SUM(CASE
WHEN adjustment_amount <= -4500 THEN adjustment_amount ELSE 0
END), 2) AS amount_in_that_range,
MIN(adjustment_amount) AS minimum_amount
FROM fli_financial_adjustments
WHERE adjustment_amount < 0;


------------------------------------------------------------------------------------------------
# Validate fli_payments
SELECT * FROM fli_vendor_bills;
SELECT * FROM fli_payments;
-- Table structure:
DESCRIBE fli_payments;

-- Query 1 — Overall payment profile:
SELECT COUNT(*) AS total_payments,
COUNT(DISTINCT payment_id) AS unique_payment_ids,
COUNT(DISTINCT invoice_id) AS unique_invoice_references,
COUNT(DISTINCT bill_id) AS unique_bill_references,
ROUND(SUM(amount), 2) AS total_payment_amount,
ROUND(AVG(amount), 2) AS average_payment_amount,
MIN(amount) AS minimum_payment,
MAX(amount) AS maximum_payment
FROM fli_payments;


-- Query 2 — Missing and invalid values:
SELECT
SUM(invoice_id IS NULL) AS missing_invoice_id,
SUM(bill_id IS NULL) AS missing_bill_id,
SUM(amount IS NULL) AS missing_amount,
SUM(amount <= 0) AS non_positive_amount,
SUM(payment_date IS NULL) AS missing_payment_date,    
SUM(payment_method IS NULL) AS missing_payment_method,
SUM(transaction_fee IS NULL) AS missing_transaction_fee,
SUM(transaction_fee < 0) AS negative_transaction_fee
FROM fli_payments;


-- Query 3 — Payment method distribution:
SELECT payment_method,
COUNT(*) AS payment_count,
ROUND(SUM(amount), 2) AS total_amount,
ROUND(AVG(amount), 2) AS average_amount,
ROUND(AVG(transaction_fee), 2) AS average_fee
FROM fli_payments
GROUP BY payment_method
ORDER BY payment_count DESC;


-- Query 4 — Invoice and bill reference patterns:
SELECT 
CASE
WHEN invoice_id IS NOT NULL AND bill_id IS NOT NULL THEN 'Both references'
WHEN invoice_id IS NOT NULL AND bill_id IS NULL THEN 'Invoice only'
WHEN invoice_id IS NULL AND bill_id IS NOT NULL THEN 'Bill only'
ELSE 'Neither reference'
END AS reference_type,
COUNT(*) AS payment_count,
ROUND(SUM(amount), 2) AS total_amount
FROM fli_payments
GROUP BY reference_type
ORDER BY payment_count DESC;


-- Query 5 — Payment date coverage:
SELECT MIN(payment_date) AS earliest_payment,
MAX(payment_date) AS latest_payment,
COUNT(DISTINCT payment_date) AS distinct_payment_dates,
COUNT(DISTINCT YEAR(payment_date)) AS distinct_years
FROM fli_payments;


# Payment reference integrity
SELECT * FROM fli_sales_invoices;
-- Query 6 — Unmatched invoice references:
SELECT COUNT(*) AS unmatched_invoice_references
FROM fli_payments p
LEFT JOIN fli_sales_invoices i ON p.invoice_id = i.invoice_id
WHERE p.invoice_id IS NOT NULL AND i.invoice_id IS NULL;


-- Query 7 — Unmatched bill references:
SELECT COUNT(*) AS unmatched_bill_references
FROM fli_payments p
LEFT JOIN fli_vendor_bills b ON p.bill_id = b.bill_id
WHERE p.bill_id IS NOT NULL AND b.bill_id IS NULL;


-- Query 8 — Inspect payments containing both references:
SELECT payment_id, invoice_id, bill_id, amount,
payment_date, payment_method, transaction_fee
FROM fli_payments
WHERE invoice_id IS NOT NULL 
AND bill_id IS NOT NULL
ORDER BY payment_id
LIMIT 30;


-- Query 9 — Transaction fee profile:
SELECT payment_method,
COUNT(*) AS payment_count,
ROUND(SUM(amount), 2) AS total_payment_amount,
ROUND(SUM(transaction_fee), 2) AS total_transaction_fee,
ROUND(AVG(transaction_fee), 2) AS average_fee,
ROUND(100 * SUM(transaction_fee) / SUM(amount), 2) AS fee_percentage
FROM fli_payments
GROUP BY payment_method;


-- Query 10 — Check duplicate payment combinations:
SELECT invoice_id, bill_id, amount,
COUNT(*) AS occurrence_count
FROM fli_payments
GROUP BY invoice_id, bill_id, amount
HAVING COUNT(*) > 1
ORDER BY occurrence_count DESC;


# Payment fee anomaly investigation
-- Query 11 — Identify transaction fees exceeding payment amounts:
SELECT payment_id, payment_method, amount, transaction_fee,
ROUND(transaction_fee / NULLIF(amount, 0) * 100, 2) AS fee_percentage
FROM fli_payments
WHERE transaction_fee > amount
ORDER BY fee_percentage DESC;


-- Query 12 — Overall fee anomaly profile:
SELECT COUNT(*) AS total_payments,
SUM(transaction_fee > amount) AS fees_exceeding_payment,
SUM(transaction_fee = amount) AS fees_equal_to_payment,
SUM(transaction_fee < 0) AS negative_fees,
ROUND(MAX(transaction_fee), 2) AS maximum_fee,
ROUND(AVG(transaction_fee), 2) AS average_fee,
ROUND(SUM(transaction_fee) / NULLIF(SUM(amount), 0) * 100, 2) AS overall_fee_percentage
FROM fli_payments;


-- Query 13 — Count payments with both references:
SELECT COUNT(*) AS total_payments,
SUM(invoice_id IS NOT NULL
AND bill_id IS NOT NULL) AS both_references,
SUM(invoice_id IS NOT NULL
AND bill_id IS NULL) AS invoice_only,
SUM(invoice_id IS NULL 
AND bill_id IS NOT NULL) AS bill_only,
SUM(invoice_id IS NULL 
AND bill_id IS NULL) AS neither_reference
FROM fli_payments;


-- Query 14 — Fee anomalies by payment method:
SELECT payment_method,
COUNT(*) AS total_payments,
SUM(transaction_fee > amount) AS anomalous_payments,
ROUND(SUM(transaction_fee > amount) * 100.0/ COUNT(*), 2) AS anomaly_percentage,
ROUND(SUM(amount), 2) AS payment_amount,
ROUND(SUM(transaction_fee), 2) AS total_fees
FROM fli_payments
GROUP BY payment_method
ORDER BY anomaly_percentage DESC;


-- Query 15 — Categorize fee severity:
SELECT CASE
WHEN transaction_fee > amount THEN '1. Fee exceeds payment'
WHEN transaction_fee / NULLIF(amount, 0) > 0.10 THEN '2. Fee above 10%'
WHEN transaction_fee / NULLIF(amount, 0) > 0.05 THEN '3. Fee between 5-10%'
ELSE '4. Fee at or below 5%'
END AS fee_category,
COUNT(*) AS payment_count,
ROUND(SUM(amount), 2) AS payment_amount,
ROUND(SUM(transaction_fee), 2) AS total_fees
FROM fli_payments
GROUP BY fee_category
ORDER BY fee_category;


-- Query 16 — Inspect table structures:
DESCRIBE fli_payments;

DESCRIBE fli_sales_invoices;

DESCRIBE fli_vendor_bills;


# Investigate the 234 dual-reference payments
-- Query 17 — Compare linked invoice and vendor bill:
SELECT COUNT(*) AS both_reference_payments,
SUM(i.invoice_id IS NOT NULL) AS matched_invoices,
SUM(b.bill_id IS NOT NULL) AS matched_bills,
SUM(i.account_id = b.account_id) AS same_account_id,
SUM(i.account_id <> b.account_id) AS different_account_id,
SUM(i.account_id IS NULL OR b.account_id IS NULL) AS missing_account_id
FROM fli_payments p
LEFT JOIN fli_sales_invoices i ON p.invoice_id = i.invoice_id
LEFT JOIN fli_vendor_bills b ON p.bill_id = b.bill_id
WHERE p.invoice_id IS NOT NULL AND p.bill_id IS NOT NULL;


-- Query 18 — Inspect individual linked records:
SELECT p.payment_id, p.amount AS payment_amount, p.payment_date, 
i.invoice_id, i.account_id AS invoice_account, i.total_amount AS invoice_amount, 
i.payment_status AS invoice_status, b.bill_id, b.account_id AS bill_account,
b.amount_due AS bill_amount, b.payment_status AS bill_status
FROM fli_payments p
LEFT JOIN fli_sales_invoices i ON p.invoice_id = i.invoice_id
LEFT JOIN fli_vendor_bills b ON p.bill_id = b.bill_id
WHERE p.invoice_id IS NOT NULL AND p.bill_id IS NOT NULL
ORDER BY p.payment_id
LIMIT 25;



---------------------------------------------------------------------------------------------------
# Determine the intended business logic
-- Query 19 — Does payment amount match invoice or bill amounts?
SELECT CASE
WHEN p.amount = i.total_amount AND p.amount = b.amount_due THEN 'Matches both'
WHEN p.amount = i.total_amount THEN 'Matches invoice'
WHEN p.amount = b.amount_due THEN 'Matches vendor bill'
WHEN p.amount = i.total_amount + b.amount_due THEN 'Matches invoice + bill'
ELSE 'Matches neither'
END AS amount_relationship,
COUNT(*) AS payment_count,
ROUND(SUM(p.amount), 2) AS total_payment_amount
FROM fli_payments p
JOIN fli_sales_invoices i ON p.invoice_id = i.invoice_id
JOIN fli_vendor_bills b ON p.bill_id = b.bill_id
WHERE p.invoice_id IS NOT NULL AND p.bill_id IS NOT NULL
GROUP BY amount_relationship
ORDER BY payment_count DESC;


-- Query 20 — Compare invoice and bill payment statuses:
SELECT CONCAT(i.payment_status,' / ',b.payment_status) AS status_combination,
COUNT(*) AS payment_count,
ROUND(SUM(p.amount), 2) AS total_payment_amount
FROM fli_payments p
JOIN fli_sales_invoices i ON p.invoice_id = i.invoice_id
JOIN fli_vendor_bills b ON p.bill_id = b.bill_id
WHERE p.invoice_id IS NOT NULL AND p.bill_id IS NOT NULL
GROUP BY status_combination
ORDER BY payment_count DESC;


-- Query 21 — Inspect the account master table:
DESCRIBE fli_accounts;

SELECT * FROM fli_accounts
LIMIT 20;


# Final investigation before closing payment validation
-- Query 22 — Compare linked account classifications:
SELECT
ia.account_type AS invoice_account_type,
ba.account_type AS bill_account_type,
ia.currency AS invoice_currency, 
ba.currency AS bill_currency,
COUNT(*) AS payment_count,
SUM(ia.account_id = ba.account_id) AS same_account,
ROUND(SUM(p.amount), 2) AS total_payment_amount
FROM fli_payments p
JOIN fli_sales_invoices i ON p.invoice_id = i.invoice_id
JOIN fli_vendor_bills b ON p.bill_id = b.bill_id
JOIN fli_accounts ia ON i.account_id = ia.account_id
JOIN fli_accounts ba ON b.account_id = ba.account_id
WHERE p.invoice_id IS NOT NULL AND p.bill_id IS NOT NULL
GROUP BY ia.account_type, ba.account_type, ia.currency, ba.currency
ORDER BY payment_count DESC;


-- Query 23 — Inspect actual account relationships:
SELECT p.payment_id, p.amount,
ia.account_name AS invoice_account_name,
ia.account_type AS invoice_account_type,
ia.currency AS invoice_currency,
ba.account_name AS bill_account_name,
ba.account_type AS bill_account_type,
ba.currency AS bill_currency
FROM fli_payments p
JOIN fli_sales_invoices i ON p.invoice_id = i.invoice_id
JOIN fli_vendor_bills b ON p.bill_id = b.bill_id
JOIN fli_accounts ia ON i.account_id = ia.account_id
JOIN fli_accounts ba ON b.account_id = ba.account_id
WHERE p.invoice_id IS NOT NULL AND p.bill_id IS NOT NULL
ORDER BY p.payment_id
LIMIT 30;

#FINDINGS: 
# Invoice and vendor bill records reference different account IDs in 232 cases.
# The linked account types include asset, liability and equity.
# Account currencies include USD, EUR and GBP.
# Some payments connect records with different currencies.
#The payment table does not contain a currency column.
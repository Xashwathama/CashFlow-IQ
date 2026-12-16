# Validate the financial adjustment data
-- Query 1 — Overall adjustment profile:
SELECT
COUNT(*) AS total_adjustments,
SUM(adjustment_amount) AS net_adjustment,
SUM(CASE WHEN adjustment_amount > 0 THEN 1 ELSE 0 END) AS positive_adjustments,
SUM(CASE WHEN adjustment_amount < 0 THEN 1 ELSE 0 END) AS negative_adjustments,
SUM(CASE WHEN adjustment_amount = 0 THEN 1 ELSE 0 END) AS zero_adjustments,
SUM(CASE WHEN adjustment_amount IS NULL THEN 1 ELSE 0 END) AS null_adjustments,
MIN(adjustment_date) AS first_adjustment_date,
MAX(adjustment_date) AS last_adjustment_date
FROM fli_financial_adjustments;


-- Query 2 — Adjustment reasons and amounts:
SELECT
adjustment_reason,
COUNT(*) AS adjustment_count,
SUM(adjustment_amount) AS net_adjustment,
AVG(adjustment_amount) AS average_adjustment
FROM fli_financial_adjustments
GROUP BY adjustment_reason
ORDER BY adjustment_count DESC;


-- Query 3 — Compare adjustments with ledger invoices by account:
WITH adjustment_summary AS (SELECT account_id,
COUNT(*) AS adjustment_count,
SUM(adjustment_amount) AS net_adjustment,
SUM(CASE WHEN adjustment_amount < 0 THEN ABS(adjustment_amount) ELSE 0 END) AS negative_adjustment_total,
SUM(CASE WHEN adjustment_amount > 0 THEN adjustment_amount ELSE 0 END) AS positive_adjustment_total
FROM fli_financial_adjustments
GROUP BY account_id
),
invoice_summary AS (SELECT account_id,
COUNT(*) AS invoice_count,
SUM(total_amount) AS total_invoice_amount,
SUM(CASE WHEN payment_status = 'paid' THEN total_amount ELSE 0 END) AS paid_invoice_amount,
SUM(CASE WHEN payment_status = 'pending' THEN total_amount ELSE 0 END) AS pending_invoice_amount
FROM fli_sales_invoices
GROUP BY account_id
)
SELECT a.account_id, a.adjustment_count, a.net_adjustment, 
a.negative_adjustment_total, a.positive_adjustment_total,
COALESCE(i.invoice_count, 0) AS invoice_count,
COALESCE(i.total_invoice_amount, 0) AS total_invoice_amount,
COALESCE(i.paid_invoice_amount, 0) AS paid_invoice_amount,
COALESCE(i.pending_invoice_amount, 0) AS pending_invoice_amount
FROM adjustment_summary a
LEFT JOIN invoice_summary i ON a.account_id = i.account_id
ORDER BY ABS(a.net_adjustment) DESC;


# Investigating the account mapping
-- Query 4 — Account master structure:
DESCRIBE fli_accounts;


-- Query 5 — Account master sample:
SELECT * FROM fli_accounts
ORDER BY account_id
LIMIT 20;


-- Query 6 — Account coverage:
SELECT COUNT(*) AS total_account,
COUNT(DISTINCT account_id) AS unique_account_id,
MIN(account_id) AS min_account_id,
MAX(account_id) AS max_account_id
FROM fli_accounts;


------------------------------------------------------------------------------------------------
# Financial Ledger data-quality validation
SELECT 'fli_accounts' AS table_name, COUNT(*) AS total_rows FROM fli_accounts
UNION ALL
SELECT 'fli_bank_statements', COUNT(*) FROM fli_bank_statements
UNION ALL
SELECT 'fli_financial_adjustments', COUNT(*) FROM fli_financial_adjustments
UNION ALL
SELECT 'fli_payments', COUNT(*) FROM fli_payments
UNION ALL
SELECT 'fli_sales_invoices', COUNT(*) FROM fli_sales_invoices
UNION ALL
SELECT 'fli_vendor_bills', COUNT(*) FROM fli_vendor_bills;


SELECT
COUNT(*) AS total_accounts,
COUNT(DISTINCT account_type) AS account_types,
COUNT(DISTINCT currency) AS currencies,
SUM(CASE WHEN account_type NOT IN ('asset','liability','equity')
OR account_type IS NULL THEN 1 ELSE 0 END) AS invalid_account_types,
SUM(CASE WHEN currency IS NULL THEN 1 ELSE 0 END) AS missing_currency,
SUM(CASE WHEN balance IS NULL THEN 1 ELSE 0 END) AS missing_balance
FROM fli_accounts;


------------------------------------------------------------------------------------------------
# Sales invoice validation
-- Query 1 — Overall invoice profile:
SELECT
COUNT(*) AS total_invoices,
COUNT(DISTINCT id) AS unique_invoice_ids,
COUNT(DISTINCT account_id) AS unique_accounts,
SUM(total_amount) AS total_invoice_amount,
AVG(total_amount) AS average_invoice_amount,
MIN(total_amount) AS minimum_invoice_amount,
MAX(total_amount) AS maximum_invoice_amount
FROM fli_sales_invoices;


-- Query 2 — Missing and invalid values:
SELECT
SUM(CASE WHEN account_id IS NULL THEN 1 ELSE 0 END) AS missing_account_id,
SUM(CASE WHEN total_amount IS NULL THEN 1 ELSE 0 END) AS missing_amount,
SUM(CASE WHEN total_amount <= 0 THEN 1 ELSE 0 END) AS non_positive_amount,
SUM(CASE WHEN issue_date IS NULL THEN 1 ELSE 0 END) AS missing_issue_date,
SUM(CASE WHEN payment_status IS NULL THEN 1 ELSE 0 END) AS missing_status
FROM fli_sales_invoices;


-- Query 3 — Payment status distribution:
SELECT payment_status,
COUNT(*) AS invoice_count,
SUM(total_amount) AS total_amount,
AVG(total_amount) AS average_amount
FROM fli_sales_invoices
GROUP BY payment_status
ORDER BY invoice_count DESC;


-- Query 4 — Account reference integrity:
SELECT COUNT(*) AS unmatched_invoice_accounts
FROM fli_sales_invoices i
LEFT JOIN fli_accounts a ON i.account_id = a.id
WHERE a.id IS NULL;


------------------------------------------------------------------------------------------------
# Vendor Bills validation 
-- Query 1 — Overall vendor bill profile:
SELECT
COUNT(*) AS total_bills,
COUNT(DISTINCT bill_id) AS unique_bill_ids,
COUNT(DISTINCT account_id) AS unique_accounts,
ROUND(SUM(amount_due), 2) AS total_bill_amount_due,
ROUND(AVG(amount_due), 2) AS average_bill_amount_due,
MIN(amount_due) AS minimum_bill_amount_due,
MAX(amount_due) AS maximum_bill_amount_due
FROM fli_vendor_bills;


-- Query 2 — Missing and invalid values:
SELECT
SUM(account_id IS NULL OR account_id = '') AS missing_account_id,
SUM(amount_due IS NULL) AS missing_amount_due,
SUM(amount_due <= 0) AS non_positive_amount_due,
SUM(due_date IS NULL) AS missing_due_date,
SUM(payment_status IS NULL OR payment_status = '') AS missing_payment_status
FROM fli_vendor_bills;


-- Query 3 — Payment status distribution:
SELECT payment_status,
COUNT(*) AS bill_count,
ROUND(SUM(amount_due), 2) AS total_amount_due,
ROUND(AVG(amount_due), 2) AS average_amount_due
FROM fli_vendor_bills
GROUP BY payment_status
ORDER BY bill_count DESC;


-- Query 4 — Account reference integrity:
SELECT COUNT(*) AS unmatched_bill_accounts
FROM fli_vendor_bills b
LEFT JOIN fli_accounts a ON b.account_id = a.account_id
WHERE a.account_id IS NULL;


------------------------------------------------------------------------------------------------
# Bank Statements validation
SELECT * FROM fli_bank_statements;
-- Query 1 — Overall bank statement profile:
SELECT
COUNT(*) AS total_transactions,
COUNT(DISTINCT transaction_id) AS unique_transaction_ids,
COUNT(DISTINCT account_id) AS unique_accounts,
ROUND(SUM(transaction_amount), 2) AS net_transaction_amount,
ROUND(AVG(transaction_amount), 2) AS average_transaction_amount,
MIN(transaction_amount) AS minimum_transaction_amount,
MAX(transaction_amount) AS maximum_transaction_amount
FROM fli_bank_statements;


-- Query 2 — Missing and invalid values:
SELECT
SUM(account_id IS NULL OR account_id = '') AS missing_account_id,
SUM(transaction_amount IS NULL) AS missing_transaction_amount,
SUM(transaction_date IS NULL) AS missing_transaction_date,
SUM(transaction_type IS NULL OR transaction_type = '') AS missing_transaction_type
FROM fli_bank_statements;


-- Query 3 — Transaction type distribution:
SELECT transaction_type,
COUNT(*) AS transaction_count,
ROUND(SUM(transaction_amount), 2) AS total_amount,
ROUND(AVG(transaction_amount), 2) AS average_amount
FROM fli_bank_statements
GROUP BY transaction_type
ORDER BY transaction_count DESC;


-- Query 4 — Account reference integrity:
SELECT COUNT(*) AS unmatched_bank_accounts
FROM fli_bank_statements b
LEFT JOIN fli_accounts a ON b.account_id = a.account_id
WHERE a.account_id IS NULL;


# Investigate transaction sign conventions
-- Query 5 — Positive vs negative transactions by type:
SELECT transaction_type,
COUNT(*) AS total_transactions,
SUM(transaction_amount > 0) AS positive_transactions,
SUM(transaction_amount < 0) AS negative_transactions,
SUM(transaction_amount = 0) AS zero_transactions,
ROUND(SUM(CASE WHEN transaction_amount > 0 THEN transaction_amount ELSE 0
END), 2) AS positive_amount,
ROUND(SUM(CASE WHEN transaction_amount < 0 THEN transaction_amount ELSE 0
END), 2) AS negative_amount
FROM fli_bank_statements
GROUP BY transaction_type;


-- Query 6 — Inspect actual transaction records:
SELECT transaction_id, account_id, transaction_date, transaction_type, transaction_amount
FROM fli_bank_statements
WHERE (transaction_type = 'deposit' AND transaction_amount < 0) 
OR (transaction_type = 'withdrawal' AND transaction_amount > 0)
ORDER BY transaction_type, transaction_amount
LIMIT 30;


 -- Query 7 — Inspect positive transactions:
SELECT transaction_id, account_id, transaction_date, transaction_type, transaction_amount
FROM fli_bank_statements
WHERE transaction_amount > 0
ORDER BY transaction_type, transaction_amount DESC;
# This will help inspect all 25 positive transactions.


-- Query 8 — Inspect the table structure:
DESCRIBE fli_bank_statements;


-- Query 9 — Inspect source records:
SELECT * FROM fli_bank_statements
ORDER BY transaction_id
LIMIT 20;


# Balancing consistency
-- Query 10 — Compare consecutive account balances:
WITH balance_check AS ( SELECT account_id, transaction_id, 
transaction_date, transaction_type, transaction_amount, balance_after_transaction,
LAG(balance_after_transaction) OVER (PARTITION BY account_id 
ORDER BY transaction_date, transaction_id) AS previous_balance
FROM fli_bank_statements
)
SELECT COUNT(*) AS consecutive_transactions,
SUM(previous_balance IS NOT NULL) AS comparable_transactions,
SUM(balance_after_transaction - previous_balance = transaction_amount) AS exact_amount_matches,
SUM(balance_after_transaction - previous_balance = -transaction_amount) AS reverse_amount_matches,
SUM(balance_after_transaction > previous_balance) AS balance_increases,
SUM(balance_after_transaction < previous_balance) AS balance_decreases
FROM balance_check;


-- Query 11 — Inspect consecutive balance movements:
WITH balance_check AS (SELECT account_id, transaction_id, 
transaction_date, transaction_type, transaction_amount, balance_after_transaction,
LAG(balance_after_transaction) OVER (PARTITION BY account_id 
ORDER BY transaction_date, transaction_id) AS previous_balance
FROM fli_bank_statements
)
SELECT account_id, transaction_id, transaction_date, transaction_type, 
transaction_amount, previous_balance, balance_after_transaction,
ROUND(balance_after_transaction - previous_balance, 2) AS actual_balance_change
FROM balance_check
WHERE previous_balance IS NOT NULL
ORDER BY account_id, transaction_date;


# My final investigation before closing table fli_bank_statements
-- Query 12 — Balance profile:
SELECT COUNT(*) AS total_transactions,
COUNT(balance_after_transaction) AS non_null_balances,
COUNT(DISTINCT balance_after_transaction) AS unique_balances,
SUM(balance_after_transaction <= 0) AS non_positive_balances,
ROUND(MIN(balance_after_transaction), 2) AS minimum_balance,
ROUND(MAX(balance_after_transaction), 2) AS maximum_balance,
ROUND(AVG(balance_after_transaction), 2) AS average_balance
FROM fli_bank_statements;


-- Query 13 — Transaction date coverage:
SELECT 
MIN(transaction_date) AS earliest_transaction,
MAX(transaction_date) AS latest_transaction,
COUNT(DISTINCT transaction_date) AS unique_transaction_dates,
COUNT(DISTINCT account_id) AS unique_accounts
FROM fli_bank_statements;


-- Query 14 — Transaction distribution by year:
SELECT 
YEAR(transaction_date) AS transaction_year,
COUNT(*) AS transaction_count,
COUNT(DISTINCT account_id) AS unique_accounts,
ROUND(SUM(transaction_amount), 2) AS net_transaction_amount,
ROUND(AVG(balance_after_transaction), 2) AS average_recorded_balance
FROM fli_bank_statements
GROUP BY YEAR(transaction_date)
ORDER BY transaction_year;


------------------------------------------------------------------------------------------------

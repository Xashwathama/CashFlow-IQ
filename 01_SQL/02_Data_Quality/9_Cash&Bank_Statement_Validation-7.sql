----- Cash & Bank Statement Validation -----
USE cashflow_iq;

-- Query 1: Overall bank statement profile
SELECT COUNT(*) AS total_transactions,
COUNT(DISTINCT transaction_id) AS unique_transactions,
COUNT(DISTINCT account_id) AS unique_accounts,
SUM(transaction_amount) AS net_transaction_amount,
MIN(transaction_date) AS first_transaction,
MAX(transaction_date) AS last_transaction,
SUM(CASE WHEN transaction_amount IS NULL THEN 1 ELSE 0 END) AS missing_amounts,
SUM(CASE WHEN balance_after_transaction IS NULL THEN 1 ELSE 0 END) AS missing_balances
FROM fli_bank_statements;


-- Query 2: Transaction type and sign consistency
SELECT transaction_type,
COUNT(*) AS transaction_count,
SUM(transaction_amount) AS total_amount,
SUM(CASE WHEN transaction_amount < 0 THEN 1 ELSE 0 END) AS negative_transactions,
SUM(CASE WHEN transaction_amount > 0 THEN 1 ELSE 0 END) AS positive_transactions,
SUM(CASE WHEN transaction_amount = 0 THEN 1 ELSE 0 END) AS zero_transactions
FROM fli_bank_statements
GROUP BY transaction_type;


-- Query 3: Sign check distribution
SELECT Sign_Check,
COUNT(*) AS transaction_count
FROM fli_bank_statements
GROUP BY Sign_Check;


-- Query 4: Identify sign inconsistencies
SELECT transaction_id, account_id, transaction_date, transaction_type,
transaction_amount, balance_after_transaction, Sign_Check
FROM fli_bank_statements
WHERE Sign_Check <> 'PASS' OR Sign_Check IS NULL
ORDER BY account_id, transaction_date;


-- Query 5: Duplicate transaction checks
SELECT account_id, transaction_date, transaction_amount, transaction_type,
COUNT(*) AS duplicate_count
FROM fli_bank_statements
GROUP BY account_id, transaction_date, transaction_amount, transaction_type
HAVING COUNT(*) > 1;


-- Query 6: Balance movement investigation
WITH balance_check AS (SELECT transaction_id, account_id, transaction_date, 
transaction_type, transaction_amount, balance_after_transaction,
LAG(balance_after_transaction) OVER (PARTITION BY account_id
ORDER BY transaction_date, transaction_id) AS previous_balance
FROM fli_bank_statements)
SELECT *, balance_after_transaction - previous_balance AS actual_balance_change,
transaction_amount AS recorded_transaction,
(balance_after_transaction - previous_balance) - transaction_amount AS balance_difference
FROM balance_check
WHERE previous_balance IS NOT NULL
ORDER BY account_id, transaction_date, transaction_id;


-- Query 7: Account-level cash movement summary
SELECT account_id,
COUNT(*) AS transaction_count,
SUM(CASE WHEN transaction_amount > 0 THEN transaction_amount ELSE 0 END) AS total_inflows,
SUM(CASE WHEN transaction_amount < 0 THEN ABS(transaction_amount) ELSE 0 END) AS total_outflows,
SUM(transaction_amount) AS net_cash_movement,
MIN(balance_after_transaction) AS minimum_balance,
MAX(balance_after_transaction) AS maximum_balance
FROM fli_bank_statements
GROUP BY account_id
ORDER BY account_id;


----- Bank Statement Investigation (SQL Batch 2) -----

USE cashflow_iq;

-- Query 3: Calculate transaction sign consistency
SELECT transaction_type, COUNT(*) AS transaction_count,
SUM(CASE WHEN transaction_type = 'deposit' AND transaction_amount < 0 THEN 1
WHEN transaction_type = 'withdrawal' AND transaction_amount > 0 THEN 1 ELSE 0
END) AS sign_inconsistencies,
SUM(CASE WHEN transaction_type = 'deposit' AND transaction_amount > 0 THEN 1
WHEN transaction_type = 'withdrawal' AND transaction_amount < 0 THEN 1 ELSE 0
END) AS sign_consistent,
SUM(CASE WHEN transaction_type = 'transfer' THEN 1
ELSE 0 END) AS transfers
FROM fli_bank_statements
GROUP BY transaction_type;


-- Query 4: Detailed transaction sign exceptions
SELECT transaction_id, account_id, transaction_date, transaction_type, transaction_amount,
CASE WHEN transaction_type = 'deposit' AND transaction_amount < 0 THEN 'NEGATIVE DEPOSIT'
WHEN transaction_type = 'withdrawal' AND transaction_amount > 0 THEN 'POSITIVE WITHDRAWAL'
ELSE 'PASS'
END AS sign_validation
FROM fli_bank_statements
WHERE (transaction_type = 'deposit' AND transaction_amount < 0)
OR (transaction_type = 'withdrawal' AND transaction_amount > 0)
ORDER BY account_id, transaction_date;


-- Query 5: Investigate balance movement direction
WITH balance_check AS (SELECT transaction_id, account_id, transaction_date,
transaction_type, transaction_amount, balance_after_transaction,
LAG(balance_after_transaction) OVER (PARTITION BY account_id
ORDER BY transaction_date, transaction_id) AS previous_balance
FROM fli_bank_statements),
movement AS (SELECT *, balance_after_transaction - previous_balance 
AS actual_balance_change FROM balance_check)
SELECT transaction_id, account_id, transaction_date, transaction_type, 
transaction_amount, previous_balance, balance_after_transaction, actual_balance_change,
CASE WHEN transaction_type = 'deposit' AND actual_balance_change <= 0
THEN 'DEPOSIT BALANCE DIRECTION MISMATCH'
WHEN transaction_type = 'withdrawal' AND actual_balance_change >= 0 
THEN 'WITHDRAWAL BALANCE DIRECTION MISMATCH'
WHEN transaction_type = 'transfer' THEN 'TRANSFER - REVIEW SEPARATELY'
ELSE 'DIRECTION CONSISTENT'
END AS balance_validation
FROM movement
WHERE previous_balance IS NOT NULL
ORDER BY account_id, transaction_date, transaction_id;


-- Query 6: Largest balance reconciliation differences
WITH balance_check AS (SELECT transaction_id, account_id, transaction_date, 
transaction_type, transaction_amount, balance_after_transaction,
LAG(balance_after_transaction) OVER (PARTITION BY account_id
ORDER BY transaction_date, transaction_id) AS previous_balance
FROM fli_bank_statements)
SELECT transaction_id, account_id, transaction_date, transaction_type, transaction_amount,
balance_after_transaction - previous_balance AS actual_balance_change,
(balance_after_transaction - previous_balance) - transaction_amount AS balance_difference
FROM balance_check
WHERE previous_balance IS NOT NULL
ORDER BY ABS((balance_after_transaction - previous_balance) - transaction_amount) DESC
LIMIT 20;


-- Query 7: Summarize observed balance movements
WITH balance_check AS ( SELECT transaction_type, 
transaction_id, account_id, balance_after_transaction,
LAG(balance_after_transaction) OVER (PARTITION BY account_id
ORDER BY transaction_date, transaction_id) AS previous_balance
FROM fli_bank_statements
)
SELECT transaction_type, COUNT(*) AS comparable_transactions,
SUM(CASE WHEN balance_after_transaction > previous_balance THEN 1 ELSE 0
END) AS balance_increased,
SUM(CASE WHEN balance_after_transaction < previous_balance THEN 1 ELSE 0
END) AS balance_decreased,
SUM(CASE WHEN balance_after_transaction = previous_balance THEN 1 ELSE 0
END) AS balance_unchanged
FROM balance_check
WHERE previous_balance IS NOT NULL
GROUP BY transaction_type;


------------------------------------------------------------------------------------------------
----- Financial adjustments validation -----
DESCRIBE fli_financial_adjustments;


-- Financial adjustments — complete SQL validation batch
USE cashflow_iq;
-- Query 1: Overall table profile and missing values
SELECT COUNT(*) AS total_adjustments,
COUNT(DISTINCT adjustment_id) AS unique_adjustment_ids,   
COUNT(DISTINCT account_id) AS unique_accounts,
SUM(adjustment_amount IS NULL) AS missing_amounts,
SUM(adjustment_reason IS NULL OR TRIM(adjustment_reason) = '') AS missing_reasons,
SUM(adjustment_date IS NULL) AS missing_dates,
MIN(adjustment_date) AS first_adjustment_date,
MAX(adjustment_date) AS last_adjustment_date,
SUM(CASE WHEN adjustment_amount < 0 THEN 1 ELSE 0 END) AS negative_adjustments,
SUM(CASE WHEN adjustment_amount > 0 THEN 1 ELSE 0 END) AS positive_adjustments,
SUM(CASE WHEN adjustment_amount = 0 THEN 1 ELSE 0 END) AS zero_adjustments
FROM fli_financial_adjustments;


-- Query 2: Adjustment amount distribution
SELECT COUNT(*) AS total_records,
ROUND(SUM(adjustment_amount), 2) AS net_adjustment_amount,
ROUND(SUM(CASE WHEN adjustment_amount > 0
THEN adjustment_amount ELSE 0 END), 2) AS total_positive_amount,
ROUND(SUM(CASE WHEN adjustment_amount < 0
THEN adjustment_amount ELSE 0 END), 2) AS total_negative_amount,
ROUND(AVG(adjustment_amount), 2) AS average_adjustment,
ROUND(MIN(adjustment_amount), 2) AS minimum_adjustment,
ROUND(MAX(adjustment_amount), 2) AS maximum_adjustment,
ROUND(AVG(ABS(adjustment_amount)), 2) AS average_absolute_adjustment
FROM fli_financial_adjustments;


-- Query 3: Adjustment profile by reason
SELECT
COALESCE(NULLIF(TRIM(adjustment_reason), ''), 'MISSING REASON') AS adjustment_reason,
COUNT(*) AS adjustment_count,
SUM(CASE WHEN adjustment_amount < 0 THEN 1 ELSE 0 END) AS negative_count,
SUM(CASE WHEN adjustment_amount > 0 THEN 1 ELSE 0 END) AS positive_count,    SUM(CASE WHEN adjustment_amount = 0 THEN 1 ELSE 0 END) AS zero_count,
ROUND(SUM(adjustment_amount), 2) AS net_adjustment_amount,
ROUND(AVG(adjustment_amount), 2) AS average_adjustment,
ROUND(MIN(adjustment_amount), 2) AS minimum_adjustment,
ROUND(MAX(adjustment_amount), 2) AS maximum_adjustment
FROM fli_financial_adjustments
GROUP BY COALESCE(NULLIF(TRIM(adjustment_reason), ''), 'MISSING REASON')
ORDER BY ABS(SUM(adjustment_amount)) DESC;


-- Query 4: Adjustment reason and sign combinations
SELECT adjustment_reason,
CASE WHEN adjustment_amount < 0 THEN 'NEGATIVE'
WHEN adjustment_amount > 0 THEN 'POSITIVE'
WHEN adjustment_amount = 0 THEN 'ZERO'
ELSE 'NULL'
END AS amount_sign,
COUNT(*) AS record_count,
ROUND(SUM(adjustment_amount), 2) AS total_amount
FROM fli_financial_adjustments
GROUP BY adjustment_reason, amount_sign
ORDER BY adjustment_reason, amount_sign;


-- Query 5: Account reference integrity
SELECT COUNT(*) AS total_adjustments,
SUM(fa.account_id IS NULL) AS missing_account_ids,
SUM(fa.account_id IS NOT NULL AND a.account_id IS NULL) AS invalid_account_references,
SUM(a.account_id IS NOT NULL) AS valid_account_references
FROM fli_financial_adjustments fa
LEFT JOIN fli_accounts a ON fa.account_id = a.account_id;


-- Query 6: Detailed invalid or missing account references
SELECT fa.adjustment_id, fa.account_id, fa.adjustment_amount, 
fa.adjustment_reason, fa.adjustment_date,
CASE WHEN fa.account_id IS NULL THEN 'MISSING ACCOUNT ID'
WHEN a.account_id IS NULL THEN 'INVALID ACCOUNT REFERENCE'
END AS account_validation
FROM fli_financial_adjustments fa
LEFT JOIN fli_accounts a ON fa.account_id = a.account_id
WHERE fa.account_id IS NULL OR a.account_id IS NULL
ORDER BY fa.adjustment_id;


-- Query 7: Largest positive and negative adjustments
(SELECT adjustment_id, account_id, adjustment_amount, adjustment_reason, 
adjustment_date, 'LARGEST POSITIVE' AS adjustment_category
FROM fli_financial_adjustments
WHERE adjustment_amount > 0
ORDER BY adjustment_amount DESC
LIMIT 10)
UNION ALL
(SELECT adjustment_id, account_id, adjustment_amount, adjustment_reason, 
adjustment_date, 'LARGEST NEGATIVE' AS adjustment_category
FROM fli_financial_adjustments
WHERE adjustment_amount < 0
ORDER BY adjustment_amount ASC
LIMIT 10)
ORDER BY adjustment_category, adjustment_amount;


-- Query 8: Adjustment magnitude distribution
SELECT CASE WHEN ABS(adjustment_amount) < 1000 THEN 'BELOW 1,000'
WHEN ABS(adjustment_amount) < 2500 THEN '1,000 TO 2,499.99'
WHEN ABS(adjustment_amount) < 4500 THEN '2,500 TO 4,499.99'
ELSE '4,500 AND ABOVE'
END AS magnitude_band,
COUNT(*) AS adjustment_count,
ROUND(SUM(adjustment_amount), 2) AS net_amount,
ROUND(SUM(ABS(adjustment_amount)), 2) AS total_absolute_amount
FROM fli_financial_adjustments
WHERE adjustment_amount IS NOT NULL
GROUP BY magnitude_band
ORDER BY CASE magnitude_band
WHEN 'BELOW 1,000' THEN 1
WHEN '1,000 TO 2,499.99' THEN 2
WHEN '2,500 TO 4,499.99' THEN 3
ELSE 4 END;


-- Query 9: Account-level adjustment concentration
SELECT fa.account_id, COUNT(*) AS adjustment_count,
SUM(CASE WHEN fa.adjustment_amount < 0 THEN 1 ELSE 0 END) AS negative_count,
SUM(CASE WHEN fa.adjustment_amount > 0 THEN 1 ELSE 0 END) AS positive_count,
ROUND(SUM(fa.adjustment_amount), 2) AS net_adjustment_amount,
ROUND(SUM(ABS(fa.adjustment_amount)), 2) AS gross_adjustment_magnitude
FROM fli_financial_adjustments fa
GROUP BY fa.account_id
ORDER BY gross_adjustment_magnitude DESC;


-- Query 10: Potential duplicate adjustment records
SELECT account_id, adjustment_amount,
adjustment_reason, adjustment_date,
COUNT(*) AS repeated_record_count,
GROUP_CONCAT(adjustment_id ORDER BY adjustment_id) AS adjustment_ids
FROM fli_financial_adjustments
GROUP BY account_id, adjustment_amount,
adjustment_reason, adjustment_date
HAVING COUNT(*) > 1
ORDER BY repeated_record_count DESC;


-- Query 11: Monthly adjustment trend
SELECT DATE_FORMAT(adjustment_date, '%Y-%m') AS adjustment_month,
COUNT(*) AS adjustment_count,
SUM(CASE WHEN adjustment_amount < 0 THEN 1 ELSE 0 END) AS negative_count,
SUM(CASE WHEN adjustment_amount > 0 THEN 1 ELSE 0 END) AS positive_count,
ROUND(SUM(adjustment_amount), 2) AS net_adjustment_amount
FROM fli_financial_adjustments
WHERE adjustment_date IS NOT NULL
GROUP BY DATE_FORMAT(adjustment_date, '%Y-%m')
ORDER BY adjustment_month;
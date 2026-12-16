----- Validate the Financial Ledger views -----
-- 1. Confirm all 11 Financial Ledger views exist
SHOW FULL TABLES
WHERE Table_type = 'VIEW'
AND Tables_in_cashflow_iq LIKE 'v_fli_%';


-- 2. Confirm row-level view counts
SELECT 'Sales invoices' AS dataset, COUNT(*) AS row_count
FROM v_fli_sales_invoice_clean
UNION ALL
SELECT 'Vendor bills', COUNT(*)
FROM v_fli_vendor_bill_clean
UNION ALL
SELECT 'Payments', COUNT(*)
FROM v_fli_payment_clean
UNION ALL
SELECT 'Bank statements', COUNT(*)
FROM v_fli_bank_statement_clean
UNION ALL
SELECT 'Adjustments', COUNT(*)
FROM v_fli_adjustment_clean;


-- 3. Invoice reconciliation
SELECT(SELECT COUNT(*) FROM fli_sales_invoices) AS source_count,
COUNT(*) AS view_count,
ROUND(SUM(total_amount), 2) AS total_invoiced
FROM v_fli_sales_invoice_clean;


-- 4. Vendor bill reconciliation
SELECT(SELECT COUNT(*) FROM fli_vendor_bills) AS source_count,
COUNT(*) AS view_count,
ROUND(SUM(amount_due), 2) AS total_billed
FROM v_fli_vendor_bill_clean;


-- 5. Payment reconciliation
-- The view must retain exactly one row per source payment.
SELECT(SELECT COUNT(*) FROM fli_payments) AS source_count,
COUNT(*) AS view_count,
COUNT(DISTINCT payment_id) AS unique_payment_ids,
ROUND(SUM(amount), 2) AS total_payment_amount,
ROUND(SUM(transaction_fee), 2) AS total_transaction_fees
FROM v_fli_payment_clean;


-- 6. Payment reference distribution
SELECT payment_reference_type, account_match_check,
COUNT(*) AS payment_count,
ROUND(SUM(amount), 2) AS payment_amount
FROM v_fli_payment_clean
GROUP BY payment_reference_type, account_match_check
ORDER BY payment_reference_type, account_match_check;


-- 7. Bank statement sign-check distribution
SELECT sign_check,
COUNT(*) AS transaction_count,
ROUND(SUM(raw_transaction_amount), 2) AS raw_signed_amount
FROM v_fli_bank_statement_clean
GROUP BY sign_check
ORDER BY transaction_count DESC;


-- 8. Adjustment sign distribution
SELECT amount_sign,
COUNT(*) AS adjustment_count,
ROUND(SUM(adjustment_amount), 2) AS raw_adjustment_total
FROM v_fli_adjustment_clean
GROUP BY amount_sign;


-- 9. Account summary row count
SELECT COUNT(*) AS account_count,
COUNT(DISTINCT account_id) AS unique_accounts
FROM v_fli_account_summary;


-- 10. Monthly summaries — row counts and totals
SELECT 'Monthly sales invoices' AS summary_name,
COUNT(*) AS month_count,
SUM(invoice_count) AS source_records,
ROUND(SUM(total_invoiced), 2) AS amount_total
FROM v_fli_monthly_sales_summary
UNION ALL
SELECT 'Monthly vendor bills',
COUNT(*),
SUM(bill_count),
ROUND(SUM(total_billed), 2)
FROM v_fli_monthly_bill_summary
UNION ALL
SELECT 'Monthly payments',
COUNT(*),
SUM(payment_count),
ROUND(SUM(total_payment_amount), 2)
FROM v_fli_monthly_payment_summary
UNION ALL
SELECT 'Monthly bank statements',
COUNT(*),
SUM(transaction_count),
ROUND(SUM(raw_signed_transaction_total), 2)
FROM v_fli_monthly_bank_summary
UNION ALL
SELECT 'Monthly adjustments',
COUNT(*),
SUM(adjustment_count),
ROUND(SUM(raw_adjustment_total), 2)
FROM v_fli_monthly_adjustment_summary;


-- 11. Data quality checks across clean views
SELECT 'Sales invoices' AS dataset, data_check, COUNT(*) AS records
FROM v_fli_sales_invoice_clean
GROUP BY data_check
UNION ALL
SELECT 'Vendor bills', data_check, COUNT(*)
FROM v_fli_vendor_bill_clean
GROUP BY data_check
UNION ALL
SELECT 'Payments', data_check, COUNT(*)
FROM v_fli_payment_clean
GROUP BY data_check
UNION ALL
SELECT 'Bank statements', data_check, COUNT(*)
FROM v_fli_bank_statement_clean
GROUP BY data_check
UNION ALL
SELECT 'Adjustments', data_check, COUNT(*)
FROM v_fli_adjustment_clean
GROUP BY data_check;
-----------------------------------------------------------------------------------------------

-------------------------- Phase 3.3G — Financial Adjustment Integrity ------------------------
USE cashflow_iq;
-- =========================================================
-- PHASE 3.3G — FINANCIAL ADJUSTMENT INTEGRITY
-- READ-ONLY INVESTIGATION
-- =========================================================

-- Q1. CONFIRM TABLE STRUCTURES
DESCRIBE fli_financial_adjustments;
DESCRIBE fli_sales_invoices;
DESCRIBE fli_accounts;


-- Q2. ADJUSTMENT CONTROL TOTALS
SELECT COUNT(*) AS total_adjustment_records,
COUNT(DISTINCT adjustment_id) AS unique_adjustment_ids,
COUNT(adjustment_amount) AS non_null_amounts,
SUM(adjustment_amount) AS net_adjustment_amount,
SUM(ABS(adjustment_amount)) AS gross_adjustment_movement,
SUM(CASE WHEN adjustment_amount > 0 THEN 1 ELSE 0 END) AS positive_adjustments,
SUM(CASE WHEN adjustment_amount < 0 THEN 1 ELSE 0 END) AS negative_adjustments,
SUM(CASE WHEN adjustment_amount = 0 THEN 1 ELSE 0 END) AS zero_adjustments,
SUM(CASE WHEN adjustment_amount IS NULL THEN 1 ELSE 0 END) AS null_adjustments,
MIN(adjustment_date) AS earliest_adjustment_date,
MAX(adjustment_date) AS latest_adjustment_date
FROM fli_financial_adjustments;


-- Q3. NULL AND MISSING-FIELD CHECK
SELECT SUM(CASE WHEN adjustment_id IS NULL THEN 1 ELSE 0 END) AS null_adjustment_idS,
SUM(CASE WHEN account_id IS NULL THEN 1 ELSE 0 END) AS null_account_ids,
SUM(CASE WHEN adjustment_amount IS NULL THEN 1 ELSE 0 END) AS null_amounts,
SUM(CASE WHEN adjustment_reason IS NULL OR TRIM(adjustment_reason) = '' THEN 1 ELSE 0 END)
AS missing_reasons,
SUM(CASE WHEN adjustment_date IS NULL THEN 1 ELSE 0 END) AS null_dates
FROM fli_financial_adjustments;


-- Q4. PRIMARY KEY AND EXACT DUPLICATE CHECKS
SELECT adjustment_id, COUNT(*) AS record_count
FROM fli_financial_adjustments
GROUP BY adjustment_id
HAVING COUNT(*) > 1;
SELECT account_id, adjustment_amount, adjustment_reason, adjustment_date,
COUNT(*) AS duplicate_count
FROM fli_financial_adjustments
GROUP BY account_id, adjustment_amount, adjustment_reason, adjustment_date
HAVING COUNT(*) > 1
ORDER BY duplicate_count DESC;


-- Q5. ADJUSTMENT DATE DISTRIBUTION
SELECT YEAR(adjustment_date) AS adjustment_year,
MONTH(adjustment_date) AS adjustment_month,
COUNT(*) AS adjustment_count,
SUM(adjustment_amount) AS net_adjustment_amount,
SUM(CASE WHEN adjustment_amount > 0 THEN adjustment_amount ELSE 0 END) AS positive_amount,
SUM(CASE WHEN adjustment_amount < 0 THEN adjustment_amount ELSE 0 END) AS negative_amount
FROM fli_financial_adjustments
GROUP BY YEAR(adjustment_date), MONTH(adjustment_date)
ORDER BY adjustment_year, adjustment_month;


-- Q6. ADJUSTMENT REASON PROFILE
SELECT adjustment_reason, COUNT(*) AS adjustment_count,
SUM(adjustment_amount) AS net_amount,
AVG(adjustment_amount) AS average_amount,
MIN(adjustment_amount) AS minimum_amount,
MAX(adjustment_amount) AS maximum_amount,
SUM(CASE WHEN adjustment_amount < 0 THEN 1 ELSE 0 END) AS negative_count,
SUM(CASE WHEN adjustment_amount > 0 THEN 1 ELSE 0 END) AS positive_count
FROM fli_financial_adjustments
GROUP BY adjustment_reason
ORDER BY COUNT(*) DESC;


-- Q7. SIGN PATTERN BY ADJUSTMENT REASON
SELECT adjustment_reason,
CASE WHEN adjustment_amount < 0 THEN 'NEGATIVE'
WHEN adjustment_amount > 0 THEN 'POSITIVE'
WHEN adjustment_amount = 0 THEN 'ZERO'
ELSE 'NULL' END AS amount_sign,
COUNT(*) AS record_count,
SUM(adjustment_amount) AS total_amount
FROM fli_financial_adjustments
GROUP BY adjustment_reason,
CASE WHEN adjustment_amount < 0 THEN 'NEGATIVE'
WHEN adjustment_amount > 0 THEN 'POSITIVE'
WHEN adjustment_amount = 0 THEN 'ZERO'
ELSE 'NULL' END
ORDER BY adjustment_reason, amount_sign;


-- Q8. ACCOUNT REFERENCE INTEGRITY AND CURRENCY
SELECT fa.account_id, a.currency, COUNT(*) AS adjustment_count,
SUM(fa.adjustment_amount) AS net_adjustment_amount,
SUM(ABS(fa.adjustment_amount)) AS gross_adjustment_movement,
SUM(CASE WHEN fa.adjustment_amount < 0 THEN 1 ELSE 0 END) AS negative_count,
SUM(CASE WHEN fa.adjustment_amount > 0 THEN 1 ELSE 0 END) AS positive_count,
CASE WHEN a.account_id IS NULL THEN 'UNMATCHED ACCOUNT'
ELSE 'ACCOUNT MATCHED' END AS account_check
FROM fli_financial_adjustments fa
LEFT JOIN fli_accounts a ON fa.account_id = a.account_id
GROUP BY fa.account_id, a.currency, a.account_id
ORDER BY ABS(SUM(fa.adjustment_amount)) DESC;


-- Q9. ADJUSTMENT CONCENTRATION BY ACCOUNT
SELECT account_id, COUNT(*) AS adjustment_count,
SUM(adjustment_amount) AS net_adjustment_amount,
SUM(ABS(adjustment_amount)) AS gross_adjustment_movement,
AVG(adjustment_amount) AS average_adjustment,
MIN(adjustment_amount) AS minimum_adjustment,
MAX(adjustment_amount) AS maximum_adjustment
FROM fli_financial_adjustments
GROUP BY account_id
ORDER BY gross_adjustment_movement DESC;


-- Q10. ACCOUNT-LEVEL ADJUSTMENT VS INVOICE COMPARISON
-- IMPORTANT: Aggregates each table BEFORE joining.
-- This prevents invoice/adjustment join fan-out.
WITH adjustment_summary AS (SELECT account_id,
COUNT(*) AS adjustment_count,
SUM(adjustment_amount) AS net_adjustment_amount,
SUM(ABS(adjustment_amount)) AS gross_adjustment_movement
FROM fli_financial_adjustments
GROUP BY account_id),
invoice_summary AS (SELECT account_id,
COUNT(*) AS invoice_count,
SUM(total_amount) AS invoice_document_total
FROM fli_sales_invoices
GROUP BY account_id)
SELECT COALESCE(ad.account_id, inv.account_id) AS account_id, a.currency,
COALESCE(ad.adjustment_count, 0) AS adjustment_count,
COALESCE(ad.net_adjustment_amount, 0) AS net_adjustment_amount,
COALESCE(ad.gross_adjustment_movement, 0) AS gross_adjustment_movement,
COALESCE(inv.invoice_count, 0) AS invoice_count,
COALESCE(inv.invoice_document_total, 0) AS invoice_document_total,
CASE WHEN ad.account_id IS NULL THEN 'NO ADJUSTMENTS'
WHEN inv.account_id IS NULL THEN 'NO INVOICES'
ELSE 'BOTH PRESENT' END AS account_coverage
FROM adjustment_summary ad
LEFT JOIN invoice_summary inv ON ad.account_id = inv.account_id
LEFT JOIN fli_accounts a ON a.account_id = COALESCE(ad.account_id, inv.account_id)

UNION ALL

SELECT inv.account_id, a.currency, 0, 0, 0, inv.invoice_count,
inv.invoice_document_total, 'NO ADJUSTMENTS'
FROM invoice_summary inv
LEFT JOIN adjustment_summary ad ON inv.account_id = ad.account_id
LEFT JOIN fli_accounts a ON a.account_id = inv.account_id
WHERE ad.account_id IS NULL
ORDER BY ABS(net_adjustment_amount) DESC;


-- Q11. LARGEST ADJUSTMENTS BY ABSOLUTE VALUE
SELECT adjustment_id, account_id, adjustment_amount, adjustment_reason, adjustment_date,
CASE WHEN adjustment_amount < 0 THEN 'NEGATIVE'
WHEN adjustment_amount > 0 THEN 'POSITIVE'
ELSE 'ZERO' END AS amount_sign
FROM fli_financial_adjustments
ORDER BY ABS(adjustment_amount) DESC
LIMIT 20;


-- Q12. NEGATIVE ADJUSTMENT INVESTIGATION
SELECT adjustment_id, account_id, adjustment_amount, adjustment_reason, adjustment_date
FROM fli_financial_adjustments
WHERE adjustment_amount < 0
ORDER BY adjustment_amount ASC;


-- Q13. MONTHLY ADJUSTMENT TREND
SELECT DATE_FORMAT(adjustment_date, '%Y-%m') AS adjustment_month,
COUNT(*) AS adjustment_count,
SUM(adjustment_amount) AS net_adjustment_amount,
SUM(ABS(adjustment_amount)) AS gross_adjustment_movement,
AVG(adjustment_amount) AS average_adjustment,
SUM(CASE WHEN adjustment_amount < 0 THEN 1 ELSE 0 END) AS negative_count,
SUM(CASE WHEN adjustment_amount > 0 THEN 1 ELSE 0 END) AS positive_count
FROM fli_financial_adjustments
GROUP BY DATE_FORMAT(adjustment_date, '%Y-%m')
ORDER BY adjustment_month;


-- Q14. ACCOUNT-LEVEL SIGN DISTRIBUTION
SELECT account_id, COUNT(*) AS total_adjustments,
SUM(CASE WHEN adjustment_amount < 0 THEN 1 ELSE 0 END) AS negative_count,
SUM(CASE WHEN adjustment_amount > 0 THEN 1 ELSE 0 END) AS positive_count,
SUM(CASE WHEN adjustment_amount = 0 THEN 1 ELSE 0 END) AS zero_count,
SUM(adjustment_amount) AS net_adjustment_amount,
SUM(CASE WHEN adjustment_amount < 0 THEN adjustment_amount ELSE 0 END) 
AS negative_amount_total,
SUM(CASE WHEN adjustment_amount > 0 THEN adjustment_amount ELSE 0 END)
AS positive_amount_total
FROM fli_financial_adjustments
GROUP BY account_id
ORDER BY ABS(SUM(adjustment_amount)) DESC;


-- Q15. ADJUSTMENT DATE OUTLIER CHECK
SELECT adjustment_id, account_id, adjustment_date, adjustment_amount, adjustment_reason,
CASE WHEN adjustment_date < '2022-01-01' THEN 'BEFORE EXPECTED PERIOD'
WHEN adjustment_date > '2023-12-31' THEN 'AFTER EXPECTED PERIOD'
ELSE 'WITHIN OBSERVED PERIOD' END AS date_check
FROM fli_financial_adjustments
WHERE adjustment_date < '2022-01-01' OR adjustment_date > '2023-12-31'
ORDER BY adjustment_date;


-- Q16. FINAL ADJUSTMENT CONTROL RECONCILIATION
SELECT COUNT(*) AS source_records,
COUNT(DISTINCT adjustment_id) AS unique_adjustment_ids,
SUM(adjustment_amount) AS net_adjustment_amount,
SUM(ABS(adjustment_amount)) AS gross_adjustment_movement,
SUM(CASE WHEN adjustment_amount < 0 THEN adjustment_amount ELSE 0 END)
AS total_negative_adjustments,
SUM(CASE WHEN adjustment_amount > 0 THEN adjustment_amount ELSE 0 END)
AS total_positive_adjustments,
SUM(CASE WHEN adjustment_amount < 0 THEN 1 ELSE 0 END) AS negative_records,
SUM(CASE WHEN adjustment_amount > 0 THEN 1 ELSE 0 END) AS positive_records
FROM fli_financial_adjustments;


----------------------- PHASE 3.3H — ADJUSTMENT-TO-INVOICE RECONCILIATION ---------------------
-- Q17 — Currency-wise adjustment control totals:
-- Q17: Currency-wise adjustment reconciliation
SELECT a.currency,
COUNT(fa.adjustment_id) AS adjustment_count,
SUM(CASE WHEN fa.adjustment_amount < 0 THEN 1
ELSE 0 END) AS negative_count,
SUM(CASE WHEN fa.adjustment_amount > 0 THEN 1
ELSE 0 END) AS positive_count,
ROUND(SUM(fa.adjustment_amount), 2) AS net_adjustment,
ROUND(SUM(ABS(fa.adjustment_amount)), 2) AS gross_adjustment_movement
FROM fli_financial_adjustments fa
JOIN fli_accounts a ON fa.account_id = a.account_id
GROUP BY a.currency
ORDER BY a.currency;


-- Q18 — Find nearest invoice for every adjustment:
-- Q18: Nearest invoice identification
WITH invoice_candidates AS (SELECT fa.adjustment_id, fa.account_id, fa.adjustment_amount,
fa.adjustment_date, i.invoice_id, i.issue_date, i.total_amount, i.payment_status,
ABS(DATEDIFF(fa.adjustment_date, i.issue_date)) AS date_gap_days,
ROW_NUMBER() OVER (PARTITION BY fa.adjustment_id
ORDER BY ABS(DATEDIFF(fa.adjustment_date, i.issue_date)), i.invoice_id) AS invoice_rank
FROM fli_financial_adjustments fa
LEFT JOIN fli_sales_invoices i ON fa.account_id = i.account_id)
SELECT adjustment_id, account_id, adjustment_amount, adjustment_date,
invoice_id, issue_date, total_amount, payment_status, date_gap_days,
CASE
WHEN invoice_id IS NULL THEN 'NO INVOICE FOUND'
WHEN date_gap_days <= 30 THEN 'WITHIN 30 DAYS'
WHEN date_gap_days <= 90 THEN 'WITHIN 90 DAYS'
ELSE 'MORE THAN 90 DAYS' END AS invoice_proximity
FROM invoice_candidates
WHERE invoice_rank = 1
ORDER BY date_gap_days DESC;


-- Q19 — Invoice proximity distribution:
-- Q19: Invoice proximity classification
WITH nearest_invoice AS ( SELECT fa.adjustment_id,
MIN(ABS(DATEDIFF(fa.adjustment_date, i.issue_date))) AS nearest_invoice_gap
FROM fli_financial_adjustments fa
LEFT JOIN fli_sales_invoices i ON fa.account_id = i.account_id
GROUP BY fa.adjustment_id)
SELECT CASE 
WHEN nearest_invoice_gap IS NULL THEN 'NO INVOICE'
WHEN nearest_invoice_gap <= 30 THEN '0-30 DAYS'
WHEN nearest_invoice_gap <= 90 THEN '31-90 DAYS'
WHEN nearest_invoice_gap <= 180 THEN '91-180 DAYS'
ELSE 'OVER 180 DAYS' END AS proximity_category,
COUNT(*) AS adjustment_count
FROM nearest_invoice
GROUP BY proximity_category
ORDER BY adjustment_count DESC;


-- Q20 — Adjustments exceeding nearest invoice amount:
-- Q20: Adjustment-to-invoice magnitude comparison
WITH invoice_candidates AS (SELECT fa.adjustment_id, fa.account_id, fa.adjustment_amount, 
fa.adjustment_date, i.invoice_id, i.issue_date, i.total_amount,
ABS(DATEDIFF(fa.adjustment_date, i.issue_date)) AS date_gap_days,
ROW_NUMBER() OVER (PARTITION BY fa.adjustment_id
ORDER BY ABS(DATEDIFF(fa.adjustment_date, i.issue_date)), i.invoice_id) AS invoice_rank
FROM fli_financial_adjustments fa
LEFT JOIN fli_sales_invoices i ON fa.account_id = i.account_id)
SELECT c.adjustment_id, c.account_id, a.currency, c.adjustment_amount,
c.invoice_id, c.issue_date, c.total_amount, c.date_gap_days,
ROUND(ABS(c.adjustment_amount)/ NULLIF(ABS(c.total_amount), 0) * 100,2) 
AS adjustment_to_invoice_pct,
CASE WHEN c.invoice_id IS NULL THEN 'NO INVOICE'
WHEN c.total_amount IS NULL THEN 'NULL INVOICE AMOUNT'
WHEN c.total_amount = 0 THEN 'ZERO INVOICE AMOUNT'
WHEN ABS(c.adjustment_amount) > ABS(c.total_amount) THEN 'ADJUSTMENT EXCEEDS INVOICE'
ELSE 'WITHIN INVOICE VALUE' END AS magnitude_check
FROM invoice_candidates c
JOIN fli_accounts a ON c.account_id = a.account_id
WHERE c.invoice_rank = 1
ORDER BY CASE WHEN c.invoice_id IS NULL THEN 1
WHEN ABS(c.adjustment_amount) > ABS(c.total_amount) THEN 2
ELSE 3 END,
adjustment_to_invoice_pct DESC;


-- Q21 — Investigate accounts with adjustments but no invoices::
-- Q21: Adjustment accounts without sales invoices
SELECT fa.account_id, a.account_name, a.account_type, 
a.currency, COUNT(*) AS adjustment_count,
ROUND(SUM(fa.adjustment_amount), 2) AS net_adjustment,
ROUND(SUM(ABS(fa.adjustment_amount)), 2) AS gross_adjustment_movement,
MIN(fa.adjustment_date) AS first_adjustment,
MAX(fa.adjustment_date) AS last_adjustment
FROM fli_financial_adjustments fa
JOIN fli_accounts a ON fa.account_id = a.account_id
LEFT JOIN fli_sales_invoices i ON fa.account_id = i.account_id
WHERE i.invoice_id IS NULL
GROUP BY fa.account_id, a.account_name, a.account_type, a.currency
ORDER BY gross_adjustment_movement DESC;



----------------- PHASE 3.3C Financial Adjustments Investigation: Assessment ------------------
/* Q22 — Account-level adjustment vs invoice control totals */
WITH adjustment_control AS (SELECT fa.account_id, ac.currency,
COUNT(*) AS adjustment_count,
SUM(fa.adjustment_amount) AS net_adjustment,
SUM(ABS(fa.adjustment_amount)) AS gross_adjustment_movement
FROM fli_financial_adjustments fa
JOIN fli_accounts ac ON fa.account_id = ac.account_id
GROUP BY fa.account_id, ac.currency),

invoice_control AS (SELECT i.account_id, ac.currency,
COUNT(*) AS invoice_count,
SUM(i.total_amount) AS total_invoice_value,
MIN(i.issue_date) AS first_invoice_date,
MAX(i.issue_date) AS last_invoice_date
FROM fli_sales_invoices i
JOIN fli_accounts ac ON i.account_id = ac.account_id
GROUP BY i.account_id, ac.currency)

SELECT a.account_id, a.currency, a.adjustment_count, 
a.net_adjustment, a.gross_adjustment_movement,
COALESCE(i.invoice_count, 0) AS invoice_count,
COALESCE(i.total_invoice_value, 0) AS total_invoice_value,
i.first_invoice_date, i.last_invoice_date,
CASE WHEN i.account_id IS NULL THEN 'NO INVOICE HISTORY'
WHEN ABS(a.net_adjustment) > ABS(i.total_invoice_value) 
THEN 'NET ADJUSTMENT EXCEEDS INVOICE VALUE'
ELSE 'WITHIN AGGREGATE INVOICE VALUE' END AS control_status
FROM adjustment_control a
LEFT JOIN invoice_control i ON a.account_id = i.account_id AND a.currency = i.currency
ORDER BY a.gross_adjustment_movement DESC;


/* Q23 — Adjustment concentration by account and currency*/
SELECT fa.account_id, ac.currency,
COUNT(*) AS adjustment_count,
SUM(CASE WHEN fa.adjustment_amount < 0 THEN 1 ELSE 0 END) AS negative_count,
SUM(CASE WHEN fa.adjustment_amount > 0 THEN 1 ELSE 0 END) AS positive_count,
ROUND(SUM(fa.adjustment_amount), 2) AS net_adjustment,
ROUND(SUM(ABS(fa.adjustment_amount)), 2) AS gross_movement,
ROUND(AVG(ABS(fa.adjustment_amount)), 2) AS avg_adjustment_size,
ROUND(MAX(ABS(fa.adjustment_amount)), 2) AS max_adjustment_size
FROM fli_financial_adjustments fa
JOIN fli_accounts ac ON fa.account_id = ac.account_id
GROUP BY fa.account_id, ac.currency
HAVING COUNT(*) > 1
ORDER BY gross_movement DESC;


/* Q24 — Inspect adjustment dates against account invoice dates */
WITH invoice_date_range AS (SELECT account_id,
MIN(issue_date) AS first_invoice_date,
MAX(issue_date) AS last_invoice_date,
COUNT(*) AS invoice_count
FROM fli_sales_invoices
GROUP BY account_id)

SELECT fa.adjustment_id, fa.account_id, ac.currency, fa.adjustment_amount, fa.adjustment_date, 
COALESCE(i.invoice_count, 0) AS invoice_count, i.first_invoice_date, i.last_invoice_date,
CASE WHEN i.account_id IS NULL THEN 'NO INVOICE HISTORY'
WHEN fa.adjustment_date < i.first_invoice_date THEN 'BEFORE FIRST INVOICE'
WHEN fa.adjustment_date > i.last_invoice_date THEN 'AFTER LAST INVOICE'
ELSE 'WITHIN INVOICE DATE RANGE'
END AS date_control_status
FROM fli_financial_adjustments fa
JOIN fli_accounts ac ON fa.account_id = ac.account_id
LEFT JOIN invoice_date_range i ON fa.account_id = i.account_id
ORDER BY fa.adjustment_date, fa.account_id;


/* Q25 — Adjustment amount distribution and risk bands */
SELECT CASE
WHEN ABS(adjustment_amount) < 100 THEN 'UNDER 100'
WHEN ABS(adjustment_amount) < 1000 THEN '100-999'
WHEN ABS(adjustment_amount) < 2500 THEN '1000-2499'
WHEN ABS(adjustment_amount) < 4000 THEN '2500-3999'
ELSE '4000 AND ABOVE' END AS adjustment_band,
COUNT(*) AS adjustment_count,
SUM(CASE WHEN adjustment_amount < 0 THEN 1 ELSE 0 END) AS negative_count,
SUM(CASE WHEN adjustment_amount > 0 THEN 1 ELSE 0 END) AS positive_count,
ROUND(SUM(adjustment_amount), 2) AS net_adjustment,
ROUND(SUM(ABS(adjustment_amount)), 2) AS gross_movement
FROM fli_financial_adjustments
GROUP BY adjustment_band
ORDER BY MIN(ABS(adjustment_amount));


/* Q26 — Consolidated adjustment control exceptions */
WITH adjustment_control AS (SELECT fa.account_id, ac.currency,
COUNT(*) AS adjustment_count,
SUM(fa.adjustment_amount) AS net_adjustment,
SUM(ABS(fa.adjustment_amount)) AS gross_movement,
SUM(CASE WHEN fa.adjustment_amount < 0 THEN 1
ELSE 0 END) AS negative_count,
SUM(CASE WHEN fa.adjustment_amount > 0 THEN 1
ELSE 0 END) AS positive_count
FROM fli_financial_adjustments fa
JOIN fli_accounts ac ON fa.account_id = ac.account_id
GROUP BY fa.account_id, ac.currency
),

invoice_control AS (SELECT i.account_id, ac.currency,
COUNT(*) AS invoice_count,
SUM(i.total_amount) AS total_invoice_value
FROM fli_sales_invoices i
JOIN fli_accounts ac ON i.account_id = ac.account_id
GROUP BY i.account_id, ac.currency),

exception_review AS (SELECT a.account_id, a.currency,
a.adjustment_count, a.negative_count, a.positive_count,
ROUND(a.net_adjustment, 2) AS net_adjustment,
ROUND(a.gross_movement, 2) AS gross_movement,
COALESCE(i.invoice_count, 0) AS invoice_count,
ROUND(COALESCE(i.total_invoice_value, 0), 2) AS total_invoice_value,
CASE WHEN i.account_id IS NULL THEN 1
ELSE 0 END AS no_invoice_flag,
CASE WHEN i.account_id IS NOT NULL
AND ABS(a.net_adjustment) > ABS(i.total_invoice_value)
THEN 1 ELSE 0
END AS adjustment_exceeds_invoice_flag,
CASE WHEN a.negative_count = a.adjustment_count THEN 1 ELSE 0
END AS all_adjustments_negative_flag
FROM adjustment_control a
LEFT JOIN invoice_control i ON a.account_id = i.account_id AND a.currency = i.currency)

SELECT *, CONCAT_WS(' | ', CASE
WHEN no_invoice_flag = 1 THEN 'NO INVOICE HISTORY' END,
CASE WHEN adjustment_exceeds_invoice_flag = 1 THEN 'NET ADJUSTMENT EXCEEDS INVOICE VALUE' END,
CASE WHEN all_adjustments_negative_flag = 1 THEN 'ALL ADJUSTMENTS NEGATIVE' END
) AS exception_reasons
FROM exception_review
WHERE no_invoice_flag = 1
OR adjustment_exceeds_invoice_flag = 1
OR all_adjustments_negative_flag = 1
ORDER BY gross_movement DESC;



----------------------------- Phase 3.3C, root-cause investigation ----------------------------
-- Q27 — Verify exact table structures:
DESCRIBE fli_financial_adjustments;

DESCRIBE fli_accounts;

DESCRIBE fli_sales_invoices;


-- Q28 — Adjustment reason analysis:
SELECT adjustment_reason,
COUNT(*) AS adjustment_count,
SUM(CASE WHEN adjustment_amount < 0 THEN 1
ELSE 0 END) AS negative_count,
SUM(CASE WHEN adjustment_amount > 0 THEN 1
ELSE 0 END) AS positive_count,
ROUND(SUM(adjustment_amount), 2) AS net_adjustment,
ROUND(SUM(ABS(adjustment_amount)), 2) AS gross_movement,
ROUND(AVG(ABS(adjustment_amount)), 2) AS avg_adjustment_size,
ROUND(MAX(ABS(adjustment_amount)), 2) AS max_adjustment_size
FROM fli_financial_adjustments
GROUP BY adjustment_reason
ORDER BY gross_movement DESC;


-- Q29 — Inspect individual adjustment records for high-value cases:
SELECT adjustment_id, account_id, adjustment_date, adjustment_reason, adjustment_amount,
CASE
WHEN adjustment_amount < 0 THEN 'NEGATIVE'
WHEN adjustment_amount > 0 THEN 'POSITIVE'
ELSE 'ZERO' END AS adjustment_direction,
CASE
WHEN ABS(adjustment_amount) >= 4000 THEN 'HIGH'
WHEN ABS(adjustment_amount) >= 2500 THEN 'MEDIUM'
ELSE 'LOW' END AS amount_band
FROM fli_financial_adjustments
WHERE ABS(adjustment_amount) >= 4000
ORDER BY ABS(adjustment_amount) DESC;


-- Q30 — Check repeated adjustment amounts:
SELECT account_id, adjustment_amount,
COUNT(*) AS occurrence_count,
MIN(adjustment_date) AS first_adjustment_date,
MAX(adjustment_date) AS last_adjustment_date,
GROUP_CONCAT(adjustment_id
ORDER BY adjustment_date) AS adjustment_ids
FROM fli_financial_adjustments
GROUP BY account_id, adjustment_amount
HAVING COUNT(*) > 1
ORDER BY occurrence_count DESC;


-- Q31 — Monthly adjustment movement:
SELECT DATE_FORMAT(adjustment_date, '%Y-%m') AS adjustment_month,
COUNT(*) AS adjustment_count,
SUM(CASE WHEN adjustment_amount < 0 THEN 1
ELSE 0 END) AS negative_count,
SUM(CASE WHEN adjustment_amount > 0 THEN 1
ELSE 0 END) AS positive_count,
ROUND(SUM(adjustment_amount), 2) AS net_adjustment,
ROUND(SUM(ABS(adjustment_amount)), 2) AS gross_movement
FROM fli_financial_adjustments
GROUP BY DATE_FORMAT(adjustment_date, '%Y-%m')
ORDER BY adjustment_month;



----------------- Phase 3.3D — Payment Allocation & Reference Investigation -------------------
-- Q32 — Verify payment table structures:
DESCRIBE fli_payments;
DESCRIBE fli_sales_invoices;
DESCRIBE fli_vendor_bills;
DESCRIBE fli_accounts;


-- Q33 — Payment linkage classification:
SELECT CASE
WHEN invoice_id IS NOT NULL AND bill_id IS NOT NULL THEN 'BOTH INVOICE AND BILL'
WHEN invoice_id IS NOT NULL AND bill_id IS NULL THEN 'INVOICE ONLY'
WHEN invoice_id IS NULL AND bill_id IS NOT NULL THEN 'BILL ONLY'
ELSE 'UNASSIGNED' END AS linkage_type,
COUNT(*) AS payment_count,
ROUND(SUM(amount), 2) AS payment_amount,
ROUND(SUM(transaction_fee), 2) AS total_transaction_fees,
ROUND(AVG(amount), 2) AS average_payment_amount,
MIN(payment_date) AS first_payment_date,
MAX(payment_date) AS last_payment_date
FROM fli_payments
GROUP BY linkage_type
ORDER BY payment_count DESC;


-- Q34 — Investigate dual-linked payments:
SELECT p.payment_id, p.invoice_id, p.bill_id, p.amount, p.payment_date,
i.account_id AS invoice_account_id, b.account_id AS bill_account_id,
CASE
WHEN i.invoice_id IS NULL THEN 'INVALID INVOICE REFERENCE'
WHEN b.bill_id IS NULL THEN 'INVALID BILL REFERENCE'
WHEN i.account_id = b.account_id THEN 'SAME ACCOUNT'
ELSE 'CROSS-ACCOUNT LINK' END AS linkage_assessment
FROM fli_payments p
LEFT JOIN fli_sales_invoices i ON p.invoice_id = i.invoice_id
LEFT JOIN fli_vendor_bills b ON p.bill_id = b.bill_id
WHERE p.invoice_id IS NOT NULL AND p.bill_id IS NOT NULL
ORDER BY linkage_assessment, p.payment_date, p.payment_id;


-- Q35 — Validate payment references:
SELECT COUNT(*) AS total_payments,
SUM(CASE WHEN p.invoice_id IS NOT NULL AND i.invoice_id IS NULL
THEN 1 ELSE 0 END) AS invalid_invoice_references,
SUM(CASE WHEN p.bill_id IS NOT NULL AND b.bill_id IS NULL
THEN 1 ELSE 0 END) AS invalid_bill_references,
SUM(CASE WHEN p.invoice_id IS NULL AND p.bill_id IS NULL
THEN 1 ELSE 0 END) AS unassigned_payments
FROM fli_payments p
LEFT JOIN fli_sales_invoices i ON p.invoice_id = i.invoice_id
LEFT JOIN fli_vendor_bills b ON p.bill_id = b.bill_id;


-- Q36 — Inspect unassigned payments:
SELECT payment_id, invoice_id, bill_id, amount, payment_date, payment_method, transaction_fee
FROM fli_payments
WHERE invoice_id IS NULL AND bill_id IS NULL
ORDER BY payment_date;


-- Q37 — Invoice-level payment allocation:
WITH invoice_payment_summary AS (SELECT
invoice_id, COUNT(*) AS payment_count,
SUM(amount) AS total_linked_payments,
SUM(transaction_fee) AS total_fees,
MIN(payment_date) AS first_payment_date,
MAX(payment_date) AS last_payment_date
FROM fli_payments
WHERE invoice_id IS NOT NULL
GROUP BY invoice_id)
SELECT i.invoice_id, i.account_id, i.total_amount AS invoice_amount,
COALESCE(p.payment_count, 0) AS payment_count,
ROUND(COALESCE(p.total_linked_payments, 0), 2) AS total_linked_payments,
ROUND(i.total_amount - COALESCE(p.total_linked_payments, 0), 2) AS calculated_difference,
ROUND(COALESCE(p.total_fees, 0), 2) AS total_fees,
p.first_payment_date, p.last_payment_date,
CASE WHEN p.invoice_id IS NULL THEN 'NO LINKED PAYMENT'
WHEN p.total_linked_payments > i.total_amount THEN 'PAYMENTS EXCEED INVOICE'
WHEN p.total_linked_payments = i.total_amount THEN 'FULLY MATCHED'
ELSE 'PARTIALLY PAID' END AS allocation_status
FROM fli_sales_invoices i
LEFT JOIN invoice_payment_summary p ON i.invoice_id = p.invoice_id
ORDER BY allocation_status, ABS(calculated_difference) DESC;


-- Q38 — Vendor-bill payment allocation:
WITH bill_payment_summary AS (SELECT 
bill_id, COUNT(*) AS payment_count,
SUM(amount) AS total_linked_payments,
SUM(transaction_fee) AS total_fees,
MIN(payment_date) AS first_payment_date,
MAX(payment_date) AS last_payment_date
FROM fli_payments
WHERE bill_id IS NOT NULL
GROUP BY bill_id)
SELECT b.bill_id, b.account_id, b.amount_due AS bill_amount,
COALESCE(p.payment_count, 0) AS payment_count,
ROUND(COALESCE(p.total_linked_payments, 0), 2) AS total_linked_payments,
ROUND(b.amount_due - COALESCE(p.total_linked_payments, 0), 2) AS calculated_difference,
ROUND(COALESCE(p.total_fees, 0), 2) AS total_fees,
p.first_payment_date, p.last_payment_date,
CASE WHEN p.bill_id IS NULL THEN 'NO LINKED PAYMENT'
WHEN p.total_linked_payments > b.amount_due THEN 'PAYMENTS EXCEED BILL'
WHEN p.total_linked_payments = b.amount_due THEN 'FULLY MATCHED'
ELSE 'PARTIALLY PAID' END AS allocation_status
FROM fli_vendor_bills b
LEFT JOIN bill_payment_summary p ON b.bill_id = p.bill_id
ORDER BY allocation_status, ABS(calculated_difference) DESC;

-- Q39 — Payment date validation:
SELECT p.payment_id, p.invoice_id, p.bill_id, p.payment_date,
i.issue_date AS invoice_issue_date, b.due_date AS bill_due_date, p.amount,
CASE
WHEN i.invoice_id IS NOT NULL AND p.payment_date < i.issue_date
THEN 'PAYMENT BEFORE INVOICE ISSUE'
WHEN b.bill_id IS NOT NULL AND p.payment_date > b.due_date
THEN 'PAYMENT AFTER BILL DUE DATE'
ELSE 'NO SELECTED DATE EXCEPTION'
END AS date_assessment
FROM fli_payments p
LEFT JOIN fli_sales_invoices i ON p.invoice_id = i.invoice_id
LEFT JOIN fli_vendor_bills b ON p.bill_id = b.bill_id
ORDER BY p.payment_date, p.payment_id;


-- Q40 — Transaction fee investigation:
SELECT payment_method,
COUNT(*) AS payment_count,
SUM(CASE
WHEN transaction_fee IS NULL THEN 1 ELSE 0
END) AS missing_fee_count,
ROUND(SUM(amount), 2) AS payment_amount,
ROUND(SUM(transaction_fee), 2) AS total_fees,
ROUND(AVG(transaction_fee), 2) AS average_fee,
ROUND(100 * SUM(transaction_fee) / NULLIF(SUM(amount), 0),4) AS fee_percentage
FROM fli_payments
GROUP BY payment_method
ORDER BY total_fees DESC;


-- Q41 — Potential duplicate payment records:
SELECT invoice_id, bill_id, amount, payment_date, payment_method,
COUNT(*) AS occurrence_count,
GROUP_CONCAT(payment_id ORDER BY payment_id) AS payment_ids
FROM fli_payments
GROUP BY invoice_id, bill_id, amount, payment_date, payment_method
HAVING COUNT(*) > 1
ORDER BY occurrence_count DESC;


-- Q42 — Consolidated payment control totals:
SELECT COUNT(*) AS total_payment_records,
SUM(amount IS NULL) AS missing_amount_count,
SUM(amount <= 0) AS non_positive_amount_count,
SUM(payment_date IS NULL) AS missing_payment_date_count,
SUM(transaction_fee IS NULL) AS missing_fee_count,
SUM(transaction_fee < 0) AS negative_fee_count,
SUM(invoice_id IS NOT NULL AND bill_id IS NOT NULL) AS dual_linked_count,
SUM(invoice_id IS NOT NULL AND bill_id IS NULL) AS invoice_only_count,
SUM(invoice_id IS NULL AND bill_id IS NOT NULL) AS bill_only_count,
SUM(invoice_id IS NULL AND bill_id IS NULL) AS unassigned_count,
ROUND(SUM(amount), 2) AS total_payment_amount,
ROUND(SUM(transaction_fee), 2) AS total_transaction_fees
FROM fli_payments;



-------------------------- Phase 3.3E: Payment Allocation Integrity ---------------------------
-- Q43 — Dual-linked account and currency comparison:
SELECT p.payment_id, p.invoice_id, p.bill_id, p.amount, p.payment_date,
i.account_id AS invoice_account_id, ai.account_name AS invoice_account_name,
ai.account_type AS invoice_account_type, ai.currency AS invoice_currency,
b.account_id AS bill_account_id, ab.account_name AS bill_account_name,
ab.account_type AS bill_account_type, ab.currency AS bill_currency,
CASE WHEN i.account_id = b.account_id THEN 'SAME ACCOUNT'
ELSE 'CROSS ACCOUNT' END AS account_check,
CASE WHEN ai.currency = ab.currency THEN 'SAME CURRENCY'
ELSE 'CURRENCY MISMATCH' END AS currency_check
FROM fli_payments p
JOIN fli_sales_invoices i ON p.invoice_id = i.invoice_id
JOIN fli_vendor_bills b ON p.bill_id = b.bill_id
LEFT JOIN fli_accounts ai ON i.account_id = ai.account_id
LEFT JOIN fli_accounts ab ON b.account_id = ab.account_id
WHERE p.invoice_id IS NOT NULL AND p.bill_id IS NOT NULL
ORDER BY p.payment_id;


-- Q44 — Dual-link integrity summary:
SELECT CASE
WHEN i.account_id = b.account_id THEN 'SAME ACCOUNT' 
ELSE 'CROSS ACCOUNT' END AS account_relationship,
CASE
WHEN ai.currency = ab.currency THEN 'SAME CURRENCY'
ELSE 'CURRENCY MISMATCH' END AS currency_relationship,
COUNT(*) AS payment_count,
ROUND(SUM(p.amount), 2) AS payment_amount,
ROUND(AVG(p.amount), 2) AS average_payment_amount
FROM fli_payments p
JOIN fli_sales_invoices i ON p.invoice_id = i.invoice_id
JOIN fli_vendor_bills b ON p.bill_id = b.bill_id
LEFT JOIN fli_accounts ai ON i.account_id = ai.account_id
LEFT JOIN fli_accounts ab ON b.account_id = ab.account_id
WHERE p.invoice_id IS NOT NULL AND p.bill_id IS NOT NULL
GROUP BY account_relationship, currency_relationship
ORDER BY payment_count DESC;


-- Q45 — Payment-to-invoice and bill amount comparison:
SELECT p.payment_id, p.invoice_id, p.bill_id, p.amount,
i.total_amount AS invoice_amount, b.amount_due AS bill_amount,
ROUND(p.amount - i.total_amount, 2) AS difference_vs_invoice,
ROUND(p.amount - b.amount_due, 2) AS difference_vs_bill,
CASE 
WHEN p.amount > i.total_amount AND p.amount > b.amount_due THEN 'EXCEEDS BOTH'
WHEN p.amount > i.total_amount THEN 'EXCEEDS INVOICE'
WHEN p.amount > b.amount_due THEN 'EXCEEDS BILL'
ELSE 'WITHIN BOTH' END AS amount_assessment
FROM fli_payments p
JOIN fli_sales_invoices i ON p.invoice_id = i.invoice_id
JOIN fli_vendor_bills b ON p.bill_id = b.bill_id
WHERE p.invoice_id IS NOT NULL AND p.bill_id IS NOT NULL
ORDER BY p.amount DESC;


-- Q46 — Payment date exceptions, independently assessed:
SELECT p.payment_id, p.invoice_id, p.bill_id, p.payment_date, i.issue_date, b.due_date,
CASE WHEN i.invoice_id IS NOT NULL AND p.payment_date < i.issue_date
THEN 'YES' ELSE 'NO' END AS before_invoice_issue,
CASE WHEN b.bill_id IS NOT NULL AND p.payment_date > b.due_date
THEN 'YES' ELSE 'NO' END AS after_bill_due_date
FROM fli_payments p
LEFT JOIN fli_sales_invoices i ON p.invoice_id = i.invoice_id
LEFT JOIN fli_vendor_bills b ON p.bill_id = b.bill_id
ORDER BY p.payment_id;


-- Q47 — Payment linkage summary by account relationship and currency:
SELECT ai.currency AS invoice_currency, ab.currency AS bill_currency, 
COUNT(*) AS payment_count,
COUNT(DISTINCT i.account_id) AS invoice_account_count,
COUNT(DISTINCT b.account_id) AS bill_account_count,
ROUND(SUM(p.amount), 2) AS payment_amount,
ROUND(SUM(p.transaction_fee), 2) AS transaction_fees
FROM fli_payments p
JOIN fli_sales_invoices i ON p.invoice_id = i.invoice_id
JOIN fli_vendor_bills b ON p.bill_id = b.bill_id
LEFT JOIN fli_accounts ai ON i.account_id = ai.account_id
LEFT JOIN fli_accounts ab ON b.account_id = ab.account_id
GROUP BY ai.currency, ab.currency
ORDER BY payment_count DESC;



-----------------------------------------------------------------------------------------------
/* PHASE 3.3F — CUMULATIVE PAYMENT-TO-DOCUMENT RECONCILIATION
   Purpose:
   1. Reconcile invoice-linked payments independently (AR).
   2. Reconcile bill-linked payments independently (AP).
   3. Identify overallocated and unpaid documents.
   4. Assess allocation exposure by currency.
   Read-only investigation. Do not modify source records.*/

/* Q48 — Invoice-level cumulative payment reconciliation (AR) */
WITH invoice_payment_totals AS (SELECT invoice_id,
COUNT(*) AS payment_count,
SUM(amount) AS total_payments,
SUM(transaction_fee) AS total_fees,
MIN(payment_date) AS first_payment_date,	
MAX(payment_date) AS last_payment_date
FROM fli_payments
WHERE invoice_id IS NOT NULL
GROUP BY invoice_id)
SELECT i.invoice_id, i.account_id, a.currency, i.issue_date, i.payment_status,
i.total_amount AS invoice_amount,
COALESCE(p.payment_count, 0) AS payment_count,
COALESCE(p.total_payments, 0) AS total_payments,
i.total_amount - COALESCE(p.total_payments, 0) AS remaining_amount,
COALESCE(p.total_fees, 0) AS total_transaction_fees,
p.first_payment_date, p.last_payment_date,
CASE WHEN p.invoice_id IS NULL THEN 'NO LINKED PAYMENT'
WHEN p.total_payments > i.total_amount THEN 'OVERALLOCATED'
WHEN p.total_payments = i.total_amount THEN 'FULLY MATCHED'
WHEN p.total_payments < i.total_amount THEN 'PARTIALLY PAID'
END AS reconciliation_status
FROM fli_sales_invoices i
LEFT JOIN invoice_payment_totals p ON i.invoice_id = p.invoice_id
LEFT JOIN fli_accounts a ON i.account_id = a.account_id
ORDER BY remaining_amount ASC;


/* Q49 — Invoice reconciliation summary */
WITH invoice_payment_totals AS (SELECT invoice_id,
COUNT(*) AS payment_count,
SUM(amount) AS total_payments
FROM fli_payments
WHERE invoice_id IS NOT NULL
GROUP BY invoice_id),
invoice_reconciliation AS (SELECT i.invoice_id, i.total_amount,
COALESCE(p.payment_count, 0) AS payment_count,
COALESCE(p.total_payments, 0) AS total_payments,
i.total_amount - COALESCE(p.total_payments, 0) AS remaining_amount
FROM fli_sales_invoices i
LEFT JOIN invoice_payment_totals p ON i.invoice_id = p.invoice_id)
SELECT COUNT(*) AS invoice_count,
SUM(CASE WHEN payment_count = 0 THEN 1 
ELSE 0 END) AS invoices_without_linked_payments,
SUM(CASE WHEN payment_count > 0 THEN 1 
ELSE 0 END) AS invoices_with_linked_payments,
SUM(CASE WHEN total_payments > total_amount THEN 1 
ELSE 0 END) AS overallocated_invoice_count,
SUM(CASE WHEN total_payments = total_amount THEN 1 
ELSE 0 END) AS fully_matched_invoice_count,
SUM(CASE WHEN total_payments < total_amount AND payment_count > 0 THEN 1 
ELSE 0 END) AS partially_paid_invoice_count,
SUM(total_amount) AS total_invoice_amount,
SUM(total_payments) AS total_linked_payments,
SUM(remaining_amount) AS net_remaining_amount,
SUM(CASE WHEN remaining_amount < 0 THEN ABS(remaining_amount) 
ELSE 0 END) AS total_overallocation_amount
FROM invoice_reconciliation;


/* Q50 — Vendor-bill cumulative payment reconciliation (AP) */
WITH bill_payment_totals AS (SELECT bill_id,
COUNT(*) AS payment_count,
SUM(amount) AS total_payments,
SUM(transaction_fee) AS total_fees,
MIN(payment_date) AS first_payment_date,
MAX(payment_date) AS last_payment_date
FROM fli_payments
WHERE bill_id IS NOT NULL
GROUP BY bill_id)
SELECT b.bill_id, b.account_id, a.currency, 
b.due_date, b.amount_due AS bill_amount,
COALESCE(p.payment_count, 0) AS payment_count,
COALESCE(p.total_payments, 0) AS total_payments,
b.amount_due - COALESCE(p.total_payments, 0) AS remaining_amount,
COALESCE(p.total_fees, 0) AS total_transaction_fees,
p.first_payment_date, p.last_payment_date,
CASE WHEN p.bill_id IS NULL THEN 'NO LINKED PAYMENT'
WHEN p.total_payments > b.amount_due THEN 'OVERALLOCATED'
WHEN p.total_payments = b.amount_due THEN 'FULLY MATCHED'
WHEN p.total_payments < b.amount_due THEN 'PARTIALLY PAID'
END AS reconciliation_status
FROM fli_vendor_bills b
LEFT JOIN bill_payment_totals p ON b.bill_id = p.bill_id
LEFT JOIN fli_accounts a ON b.account_id = a.account_id
ORDER BY remaining_amount ASC;


/* Q51 — Vendor-bill reconciliation summary */
WITH bill_payment_totals AS (SELECT bill_id,
COUNT(*) AS payment_count,
SUM(amount) AS total_payments
FROM fli_payments
WHERE bill_id IS NOT NULL
GROUP BY bill_id),
bill_reconciliation AS (SELECT b.bill_id, b.amount_due,
COALESCE(p.payment_count, 0) AS payment_count,
COALESCE(p.total_payments, 0) AS total_payments,
b.amount_due - COALESCE(p.total_payments, 0) AS remaining_amount
FROM fli_vendor_bills b
LEFT JOIN bill_payment_totals p ON b.bill_id = p.bill_id)
SELECT COUNT(*) AS bill_count,
SUM(CASE WHEN payment_count = 0 THEN 1 ELSE 0 END) AS bills_without_linked_payments,
SUM(CASE WHEN payment_count > 0 THEN 1 ELSE 0 END) AS bills_with_linked_payments,
SUM(CASE WHEN total_payments > amount_due THEN 1 ELSE 0 END) AS overallocated_bill_count,
SUM(CASE WHEN total_payments = amount_due THEN 1 ELSE 0 END) AS fully_matched_bill_count,
SUM(CASE WHEN total_payments < amount_due AND payment_count > 0 THEN 1 
ELSE 0 END) AS partially_paid_bill_count,
SUM(amount_due) AS total_bill_amount,
SUM(total_payments) AS total_linked_payments,
SUM(remaining_amount) AS net_remaining_amount,
SUM(CASE WHEN remaining_amount < 0 THEN ABS(remaining_amount) 
ELSE 0 END) AS total_overallocation_amount
FROM bill_reconciliation;


/* Q52 — AR payment allocation by currency */
WITH invoice_payment_totals AS (SELECT i.invoice_id, i.account_id,
SUM(p.amount) AS total_payments,
COUNT(p.payment_id) AS payment_count,
SUM(p.transaction_fee) AS total_fees
FROM fli_sales_invoices i
LEFT JOIN fli_payments p ON i.invoice_id = p.invoice_id
GROUP BY i.invoice_id, i.account_id)
SELECT a.currency, COUNT(*) AS invoice_count,
SUM(CASE WHEN p.payment_count > 0 THEN 1 ELSE 0 END) AS invoices_with_payments,
SUM(p.payment_count) AS linked_payment_count,
SUM(p.total_payments) AS total_invoice_linked_payments,
SUM(p.total_fees) AS total_transaction_fees
FROM invoice_payment_totals p
LEFT JOIN fli_accounts a ON p.account_id = a.account_id
GROUP BY a.currency
ORDER BY a.currency;


/* Q53 — AP payment allocation by currency */
WITH bill_payment_totals AS (SELECT b.bill_id, b.account_id,
SUM(p.amount) AS total_payments,
COUNT(p.payment_id) AS payment_count,
SUM(p.transaction_fee) AS total_fees
FROM fli_vendor_bills b
LEFT JOIN fli_payments p ON b.bill_id = p.bill_id
GROUP BY b.bill_id, b.account_id)
SELECT a.currency, COUNT(*) AS bill_count,
SUM(CASE WHEN p.payment_count > 0 THEN 1 ELSE 0 END) AS bills_with_payments,
SUM(p.payment_count) AS linked_payment_count,
SUM(p.total_payments) AS total_bill_linked_payments,
SUM(p.total_fees) AS total_transaction_fees
FROM bill_payment_totals p
LEFT JOIN fli_accounts a ON p.account_id = a.account_id
GROUP BY a.currency
ORDER BY a.currency;


/* Q54 — Payment population reconciliation by linkage type */
SELECT CASE
WHEN invoice_id IS NOT NULL AND bill_id IS NOT NULL THEN 'DUAL-LINKED'
WHEN invoice_id IS NOT NULL AND bill_id IS NULL THEN 'INVOICE-ONLY'
WHEN invoice_id IS NULL AND bill_id IS NOT NULL THEN 'BILL-ONLY'
ELSE 'UNASSIGNED' END AS linkage_type,
COUNT(*) AS payment_count,
SUM(amount) AS payment_amount,
SUM(transaction_fee) AS transaction_fees,
AVG(amount) AS average_payment_amount,
MIN(payment_date) AS first_payment_date,
MAX(payment_date) AS last_payment_date
FROM fli_payments
GROUP BY linkage_type
ORDER BY payment_count DESC;



-----------------------------------------------------------------------------------------------
 -------------------- PHASE 3.3G — PAYMENT ALLOCATION EXCEPTION REGISTER ----------------------
/* Objective:
   Determine which financial-ledger payments are suitable candidates
   for AR/AP reconciliation and which require quarantine or review.

   Source tables:
   fli_payments
   fli_sales_invoices
   fli_vendor_bills
   fli_accounts

   Output:
   Temporary payment exception register + 8 investigations.

   IMPORTANT:
   - Does not update source data.
   - Does not delete any records.
   - Dual-linked payments are quarantined for review.
   - Payment-after-due-date is a lateness indicator, not an error.*/

-- Q55 — BUILD PAYMENT ALLOCATION EXCEPTION REGISTER

DROP TEMPORARY TABLE IF EXISTS tmp_fli_payment_exception_register;

CREATE TEMPORARY TABLE tmp_fli_payment_exception_register AS
SELECT p.payment_id, p.invoice_id, p.bill_id, p.amount AS payment_amount,
p.transaction_fee, p.payment_date, p.payment_method,
CASE WHEN p.invoice_id IS NOT NULL AND p.bill_id IS NOT NULL THEN 'DUAL-LINKED'
WHEN p.invoice_id IS NOT NULL AND p.bill_id IS NULL THEN 'INVOICE-ONLY'
WHEN p.invoice_id IS NULL AND p.bill_id IS NOT NULL THEN 'BILL-ONLY'
ELSE 'UNASSIGNED' END AS linkage_type,

/* ---------------- AR DOCUMENT DETAILS ---------------- */
i.account_id AS invoice_account_id, ia.currency AS invoice_currency,
i.issue_date, i.payment_status, i.total_amount AS invoice_amount,
COALESCE(it.invoice_payment_count, 0) AS invoice_payment_count,
COALESCE(it.total_invoice_payments, 0) AS total_invoice_linked_payments,

/* ---------------- AP DOCUMENT DETAILS ---------------- */
b.account_id AS bill_account_id, ba.currency AS bill_currency,
b.due_date, b.amount_due AS bill_amount,
COALESCE(bt.bill_payment_count, 0) AS bill_payment_count,
COALESCE(bt.total_bill_payments, 0) AS total_bill_linked_payments,

/* ---------------- REFERENCE VALIDATION ---------------- */
CASE WHEN p.invoice_id IS NOT NULL AND i.invoice_id IS NULL THEN 1
ELSE 0 END AS missing_invoice_reference,
CASE WHEN p.bill_id IS NOT NULL AND b.bill_id IS NULL THEN 1
ELSE 0 END AS missing_bill_reference,

/* ---------------- ACCOUNT VALIDATION ---------------- */
CASE WHEN p.invoice_id IS NOT NULL AND p.bill_id IS NOT NULL
AND i.account_id IS NOT NULL AND b.account_id IS NOT NULL
AND i.account_id <> b.account_id THEN 1 ELSE 0 
END AS cross_account_flag,
CASE WHEN p.invoice_id IS NOT NULL AND p.bill_id IS NOT NULL
AND ia.currency IS NOT NULL AND ba.currency IS NOT NULL
AND ia.currency <> ba.currency THEN 1 ELSE 0
END AS currency_mismatch_flag,

/* ---------------- PAYMENT DATE VALIDATION ---------------- */
CASE WHEN i.issue_date IS NOT NULL AND p.payment_date < i.issue_date
THEN 1 ELSE 0 END AS payment_before_invoice_issue,
CASE WHEN b.due_date IS NOT NULL AND p.payment_date > b.due_date
THEN 1 ELSE 0 END AS payment_after_bill_due,

/* ---------------- INDIVIDUAL AMOUNT CHECKS ---------------- */
CASE WHEN i.total_amount IS NOT NULL AND p.amount > i.total_amount
THEN 1 ELSE 0 END AS individual_payment_exceeds_invoice,
CASE WHEN b.amount_due IS NOT NULL AND p.amount > b.amount_due
THEN 1 ELSE 0 END AS individual_payment_exceeds_bill,

/* ---------------- CUMULATIVE ALLOCATION CHECKS ---------------- */
CASE WHEN i.total_amount IS NOT NULL 
AND COALESCE(it.total_invoice_payments, 0) > i.total_amount
THEN 1 ELSE 0 END AS invoice_cumulative_overallocated,
CASE WHEN b.amount_due IS NOT NULL
AND COALESCE(bt.total_bill_payments, 0) > b.amount_due
THEN 1 ELSE 0 END AS bill_cumulative_overallocated,

/* ---------------- FINAL DISPOSITION ---------------- */
CASE WHEN p.invoice_id IS NULL AND p.bill_id IS NULL THEN 'UNASSIGNED'
WHEN (p.invoice_id IS NOT NULL AND i.invoice_id IS NULL)
OR (p.bill_id IS NOT NULL AND b.bill_id IS NULL) THEN 'MANUAL_REVIEW'
WHEN p.invoice_id IS NOT NULL AND p.bill_id IS NOT NULL THEN 'DUAL_LINK_QUARANTINE'
WHEN p.invoice_id IS NOT NULL AND p.bill_id IS NULL THEN 'AR_CANDIDATE'
WHEN p.invoice_id IS NULL AND p.bill_id IS NOT NULL THEN 'AP_CANDIDATE'
ELSE 'MANUAL_REVIEW' END AS final_disposition
FROM fli_payments p
LEFT JOIN fli_sales_invoices i ON p.invoice_id = i.invoice_id
LEFT JOIN fli_accounts ia ON i.account_id = ia.account_id
LEFT JOIN fli_vendor_bills b ON p.bill_id = b.bill_id
LEFT JOIN fli_accounts ba ON b.account_id = ba.account_id
LEFT JOIN (SELECT invoice_id,
COUNT(*) AS invoice_payment_count,
SUM(amount) AS total_invoice_payments
FROM fli_payments
WHERE invoice_id IS NOT NULL
GROUP BY invoice_id) it ON p.invoice_id = it.invoice_id
LEFT JOIN (SELECT bill_id,
COUNT(*) AS bill_payment_count,
SUM(amount) AS total_bill_payments
FROM fli_payments
WHERE bill_id IS NOT NULL
GROUP BY bill_id) bt ON p.bill_id = bt.bill_id;



-- Q56 — COMPLETE PAYMENT POPULATION SUMMARY
SELECT final_disposition, COUNT(*) AS payment_count,
ROUND(SUM(payment_amount), 2) AS total_payment_amount,
ROUND(SUM(transaction_fee), 2) AS total_transaction_fees,
ROUND(AVG(payment_amount), 2) AS average_payment_amount,
MIN(payment_date) AS first_payment_date,
MAX(payment_date) AS last_payment_date
FROM tmp_fli_payment_exception_register
GROUP BY final_disposition
ORDER BY payment_count DESC;



-- Q57 — EXCEPTION FLAG SUMMARY
SELECT COUNT(*) AS total_payment_records,
SUM(missing_invoice_reference) AS missing_invoice_reference_count,
SUM(missing_bill_reference) AS missing_bill_reference_count,
SUM(cross_account_flag) AS cross_account_payment_count,
SUM(currency_mismatch_flag) AS currency_mismatch_payment_count,
SUM(payment_before_invoice_issue) AS payment_before_invoice_count,
SUM(payment_after_bill_due)  AS payment_after_bill_due_count,
SUM(individual_payment_exceeds_invoice) AS individual_amount_exceeds_invoice_count,
SUM(individual_payment_exceeds_bill) AS individual_amount_exceeds_bill_count,
SUM(invoice_cumulative_overallocated) AS payments_linked_to_overallocated_invoices,
SUM(bill_cumulative_overallocated) AS payments_linked_to_overallocated_bills
FROM tmp_fli_payment_exception_register;



-- Q58 — DUAL-LINKED PAYMENT INVESTIGATION
SELECT payment_id, invoice_id, bill_id, payment_amount, transaction_fee, payment_date,
invoice_account_id, bill_account_id, invoice_currency, bill_currency, cross_account_flag, 
currency_mismatch_flag, invoice_amount, bill_amount, total_invoice_linked_payments, 
total_bill_linked_payments, invoice_cumulative_overallocated, bill_cumulative_overallocated,
payment_before_invoice_issue, payment_after_bill_due, final_disposition
FROM tmp_fli_payment_exception_register
WHERE final_disposition = 'DUAL_LINK_QUARANTINE'
ORDER BY currency_mismatch_flag DESC, cross_account_flag DESC, payment_amount DESC;



-- Q59 — AR CANDIDATE PAYMENT REVIEW
SELECT payment_id, invoice_id, payment_amount, transaction_fee, payment_date,
invoice_account_id, invoice_currency, issue_date, payment_status, invoice_amount,
invoice_payment_count, total_invoice_linked_payments, payment_before_invoice_issue,
individual_payment_exceeds_invoice, invoice_cumulative_overallocated,
CASE
WHEN payment_before_invoice_issue = 1 OR individual_payment_exceeds_invoice = 1
OR invoice_cumulative_overallocated = 1 THEN 'AR_CANDIDATE_WITH_EXCEPTIONS'
ELSE 'AR_CANDIDATE_REQUIRES_SOURCE_VALIDATION' END AS candidate_review_status
FROM tmp_fli_payment_exception_register
WHERE final_disposition = 'AR_CANDIDATE'
ORDER BY invoice_cumulative_overallocated DESC, 
payment_before_invoice_issue DESC, payment_amount DESC;



-- Q60 — AP CANDIDATE PAYMENT REVIEW
SELECT payment_id, bill_id, payment_amount, transaction_fee, payment_date, bill_account_id, 
bill_currency, due_date, bill_amount, bill_payment_count, total_bill_linked_payments, 
payment_after_bill_due, individual_payment_exceeds_bill, bill_cumulative_overallocated,
CASE WHEN individual_payment_exceeds_bill = 1 
OR bill_cumulative_overallocated = 1 THEN 'AP_CANDIDATE_WITH_EXCEPTIONS'
ELSE 'AP_CANDIDATE_REQUIRES_SOURCE_VALIDATION' END AS candidate_review_status
FROM tmp_fli_payment_exception_register
WHERE final_disposition = 'AP_CANDIDATE'
ORDER BY bill_cumulative_overallocated DESC,
individual_payment_exceeds_bill DESC, payment_amount DESC;



-- Q61 — DOCUMENT-LEVEL OVERALLOCATION REGISTER
 #One row per affected invoice or vendor bill.
SELECT DISTINCT 'AR_INVOICE' AS document_type,
invoice_id AS document_id, invoice_account_id AS account_id, 
invoice_currency AS currency, invoice_amount AS document_amount, 
invoice_payment_count AS linked_payment_count,
total_invoice_linked_payments AS total_linked_payments,
ROUND(total_invoice_linked_payments - invoice_amount, 2) AS overallocated_amount
FROM tmp_fli_payment_exception_register
WHERE invoice_id IS NOT NULL AND invoice_cumulative_overallocated = 1

UNION ALL

SELECT DISTINCT 'AP_BILL' AS document_type, 
bill_id AS document_id, bill_account_id AS account_id,
bill_currency AS currency, bill_amount AS document_amount, 
bill_payment_count AS linked_payment_count,
total_bill_linked_payments AS total_linked_payments,
ROUND(total_bill_linked_payments - bill_amount, 2) AS overallocated_amount
FROM tmp_fli_payment_exception_register
WHERE bill_id IS NOT NULL AND bill_cumulative_overallocated = 1
ORDER BY overallocated_amount DESC;



-- Q62 — PAYMENT CANDIDATE QUALITY SUMMARY
SELECT final_disposition,
CASE WHEN final_disposition = 'AR_CANDIDATE'
AND (payment_before_invoice_issue = 1 OR individual_payment_exceeds_invoice = 1
OR invoice_cumulative_overallocated = 1) THEN 'AR_CANDIDATE_WITH_EXCEPTIONS'
WHEN final_disposition = 'AR_CANDIDATE' THEN 'AR_CANDIDATE_REQUIRES_SOURCE_VALIDATION'
WHEN final_disposition = 'AP_CANDIDATE' AND (individual_payment_exceeds_bill = 1 
OR bill_cumulative_overallocated = 1 ) THEN 'AP_CANDIDATE_WITH_EXCEPTIONS'
WHEN final_disposition = 'AP_CANDIDATE' THEN 'AP_CANDIDATE_REQUIRES_SOURCE_VALIDATION'
ELSE final_disposition END AS candidate_quality,
COUNT(*) AS payment_count,
ROUND(SUM(payment_amount), 2) AS payment_amount,
ROUND(SUM(transaction_fee), 2) AS transaction_fees
FROM tmp_fli_payment_exception_register
GROUP BY final_disposition, candidate_quality
ORDER BY payment_count DESC;


-- Q63 — KPI INPUT CANDIDATE EXPORT

/* Final record-level list for downstream validation.
   This does NOT declare records fully validated.
   It excludes dual-linked and unassigned payments.
   --------------------------------------------------------------- */
SELECT payment_id, invoice_id, bill_id, final_disposition, 
payment_amount, transaction_fee, payment_date, payment_method,
invoice_account_id, invoice_currency, issue_date, invoice_amount,
total_invoice_linked_payments, bill_account_id, bill_currency, 
due_date, bill_amount, total_bill_linked_payments, cross_account_flag, 
currency_mismatch_flag, payment_before_invoice_issue, payment_after_bill_due,
individual_payment_exceeds_invoice, individual_payment_exceeds_bill,
invoice_cumulative_overallocated, bill_cumulative_overallocated
FROM tmp_fli_payment_exception_register
WHERE final_disposition IN ('AR_CANDIDATE', 'AP_CANDIDATE')
ORDER BY final_disposition, payment_date, payment_id;



-- Q64 — REGISTER CONTROL TOTAL
#Check that the temporary register preserves all source records.
SELECT COUNT(*) AS register_record_count,
COUNT(DISTINCT payment_id) AS distinct_payment_count,
ROUND(SUM(payment_amount), 2) AS register_payment_amount,
ROUND(SUM(transaction_fee), 2) AS register_transaction_fees,
CASE WHEN COUNT(*) = 300 AND COUNT(DISTINCT payment_id) = 300
THEN 'RECORD COUNT MATCHES EXPECTED POPULATION'
ELSE 'INVESTIGATE REGISTER COMPLETENESS' 
END AS register_validation_status
FROM tmp_fli_payment_exception_register;


--------------------------------------------------------------------------------------------
-------------------- PHASE 3.3H - DOCUMENT-LEVEL PAYMENT RECONCILIATION --------------------
-- Q65: Create an independent snapshot.
-- This avoids MySQL temporary-table reopen error 1137.

DROP TEMPORARY TABLE IF EXISTS tmp_fli_payment_register_snapshot;

CREATE TEMPORARY TABLE tmp_fli_payment_register_snapshot AS
SELECT * FROM tmp_fli_payment_exception_register;


-- Q66: Invoice-level payment reconciliation.
SELECT invoice_id, COUNT(*) AS payment_count,
SUM(payment_amount) AS allocated_payment_amount,
MAX(invoice_amount) AS invoice_amount,
MAX(total_invoice_linked_payments) AS cumulative_linked_amount,    MAX(invoice_cumulative_overallocated) AS overallocated_flag,
MAX(payment_before_invoice_issue) AS pre_invoice_payment_flag,
MAX(currency_mismatch_flag) AS currency_mismatch_flag,
MAX(cross_account_flag) AS cross_account_flag
FROM tmp_fli_payment_register_snapshot
WHERE invoice_id IS NOT NULL
GROUP BY invoice_id
HAVING MAX(invoice_cumulative_overallocated) = 1
OR MAX(payment_before_invoice_issue) = 1
OR MAX(currency_mismatch_flag) = 1
OR MAX(cross_account_flag) = 1
ORDER BY allocated_payment_amount DESC;


-- Q67: Bill-level payment reconciliation.
SELECT bill_id, COUNT(*) AS payment_count,
SUM(payment_amount) AS allocated_payment_amount,
MAX(bill_amount) AS bill_amount,
MAX(total_bill_linked_payments) AS cumulative_linked_amount,
MAX(bill_cumulative_overallocated) AS overallocated_flag,
MAX(payment_after_bill_due) AS late_payment_flag,
MAX(currency_mismatch_flag) AS currency_mismatch_flag,
MAX(cross_account_flag) AS cross_account_flag
FROM tmp_fli_payment_register_snapshot
WHERE bill_id IS NOT NULL
GROUP BY bill_id
HAVING MAX(bill_cumulative_overallocated) = 1 OR MAX(payment_after_bill_due) = 1
OR MAX(currency_mismatch_flag) = 1 OR MAX(cross_account_flag) = 1
ORDER BY allocated_payment_amount DESC;


-- Q68: Check whether any candidate payment has
-- an amount exceeding its document amount.
SELECT final_disposition,
COUNT(*) AS affected_payment_count,
SUM(payment_amount) AS affected_payment_amount,
SUM(transaction_fee) AS affected_transaction_fees
FROM tmp_fli_payment_register_snapshot
WHERE (invoice_id IS NOT NULL AND payment_amount > invoice_amount)
OR (bill_id IS NOT NULL AND payment_amount > bill_amount)
GROUP BY final_disposition;


-- Q69: Payment eligibility summary.
-- Do not treat candidate classification as approval.
SELECT final_disposition,
COUNT(*) AS payment_count,
SUM(payment_amount) AS payment_amount,
SUM(transaction_fee) AS transaction_fees,
SUM(CASE WHEN cross_account_flag = 1 OR currency_mismatch_flag = 1
OR payment_before_invoice_issue = 1 OR payment_after_bill_due = 1
OR individual_payment_exceeds_invoice = 1 OR individual_payment_exceeds_bill = 1
OR invoice_cumulative_overallocated = 1 OR bill_cumulative_overallocated = 1
THEN 1 ELSE 0 END) AS payments_with_exceptions
FROM tmp_fli_payment_register_snapshot
GROUP BY final_disposition
ORDER BY payment_count DESC;


-- Q70: Final population integrity control.
SELECT COUNT(*) AS total_records,
COUNT(DISTINCT payment_id) AS distinct_payments,
SUM(payment_amount) AS total_payment_amount,
SUM(transaction_fee) AS total_transaction_fees,
SUM(CASE WHEN final_disposition = 'DUAL_LINK_QUARANTINE' 
THEN 1 ELSE 0 END) AS quarantined_records,
SUM(CASE WHEN final_disposition = 'UNASSIGNED' 
THEN 1 ELSE 0 END) AS unassigned_records,
CASE WHEN COUNT(*) = 300 AND COUNT(DISTINCT payment_id) = 300
AND ABS(SUM(payment_amount) - 517434.78) < 0.01
AND ABS(SUM(transaction_fee) - 46879.04) < 0.01
THEN 'PASS' ELSE 'FAIL' END AS population_control_status
FROM tmp_fli_payment_register_snapshot;



----------------------- PHASE 3.3I: PAYMENT-TO-BANK CORROBORATION --------------------------

-- Q71: Inspect relevant table columns and data types.
SELECT TABLE_NAME, ORDINAL_POSITION, COLUMN_NAME, COLUMN_TYPE, IS_NULLABLE, COLUMN_KEY
FROM INFORMATION_SCHEMA.COLUMNS
WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME IN ('fli_payments', 'fli_bank_statements',
'fli_accounts', 'fli_sales_invoices', 'fli_vendor_bills')
ORDER BY TABLE_NAME, ORDINAL_POSITION;


-- Q72: Inspect payment register sample records.
SELECT * FROM fli_payments
LIMIT 15;


-- Q73: Inspect bank statement sample records.
SELECT * FROM fli_bank_statements
LIMIT 20;


-- Q74: Inspect indexes and key constraints.
SHOW INDEX FROM fli_payments;

SHOW INDEX FROM fli_bank_statements;

SHOW INDEX FROM fli_accounts;



-------------------------- PHASE 3.3I — FINAL EXECUTION PACK -------------------------------

-- Q75: Build an independent payment candidate register.
DROP TEMPORARY TABLE IF EXISTS tmp_payment_bank_base;

CREATE TEMPORARY TABLE tmp_payment_bank_base AS
SELECT p.payment_id, p.invoice_id, p.bill_id, p.amount AS payment_amount, 
p.payment_date, p.payment_method, p.transaction_fee,
CASE
WHEN p.invoice_id IS NOT NULL AND p.bill_id IS NOT NULL THEN 'DUAL_LINK_QUARANTINE'
WHEN p.invoice_id IS NOT NULL AND p.bill_id IS NULL THEN 'AR_CANDIDATE'
WHEN p.invoice_id IS NULL AND p.bill_id IS NOT NULL THEN 'AP_CANDIDATE'
ELSE 'UNASSIGNED' END AS payment_disposition,
CASE
WHEN p.invoice_id IS NOT NULL AND p.bill_id IS NULL THEN i.account_id
WHEN p.invoice_id IS NULL AND p.bill_id IS NOT NULL THEN b.account_id
ELSE NULL END AS inferred_account_id
FROM fli_payments p
LEFT JOIN fli_sales_invoices i ON p.invoice_id = i.invoice_id
LEFT JOIN fli_vendor_bills b ON p.bill_id = b.bill_id;


-- Q76: Generate potential bank matches.
-- Match conditions:
-- Same inferred account
-- Transaction date within +/- 3 days
-- Exact gross amount, or amount adjusted by transaction fee
-- ABS() is used because bank transaction signs were previously
-- found to be inconsistent with transaction_type.

DROP TEMPORARY TABLE IF EXISTS tmp_payment_bank_matches;

CREATE TEMPORARY TABLE tmp_payment_bank_matches AS
SELECT p.payment_id, p.payment_disposition, p.inferred_account_id, 
p.payment_amount, p.transaction_fee, p.payment_date, bs.transaction_id, 
bs.transaction_amount, bs.transaction_date, bs.transaction_type,
ABS(bs.transaction_amount) AS bank_absolute_amount,
ABS(ABS(bs.transaction_amount) - p.payment_amount) AS gross_amount_difference,
ABS(ABS(bs.transaction_amount) - (p.payment_amount - p.transaction_fee))
AS fee_deducted_difference,
ABS(ABS(bs.transaction_amount) - (p.payment_amount + p.transaction_fee)) 
AS fee_added_difference,
DATEDIFF(bs.transaction_date, p.payment_date) AS date_difference,
CASE WHEN ABS(ABS(bs.transaction_amount) - p.payment_amount) <= 0.01
THEN 'EXACT_AMOUNT'
WHEN ABS(ABS(bs.transaction_amount) - (p.payment_amount - p.transaction_fee)) <= 0.01
THEN 'FEE_DEDUCTED'
WHEN ABS(ABS(bs.transaction_amount) - (p.payment_amount + p.transaction_fee)) <= 0.01
THEN 'FEE_ADDED'
ELSE 'NO_AMOUNT_MATCH' END AS amount_match_type
FROM tmp_payment_bank_base p
INNER JOIN fli_bank_statements bs ON bs.account_id = p.inferred_account_id
AND bs.transaction_date BETWEEN
DATE_SUB(p.payment_date, INTERVAL 3 DAY) AND DATE_ADD(p.payment_date, INTERVAL 3 DAY)
WHERE p.payment_disposition IN ('AR_CANDIDATE', 'AP_CANDIDATE')
AND p.inferred_account_id IS NOT NULL AND p.payment_date IS NOT NULL
AND p.payment_amount IS NOT NULL AND ABS(bs.transaction_amount) IS NOT NULL;


-- Q77: Payment-level bank match classification.
DROP TEMPORARY TABLE IF EXISTS tmp_payment_bank_summary;

CREATE TEMPORARY TABLE tmp_payment_bank_summary AS
SELECT p.payment_id, p.payment_disposition, 
p.inferred_account_id, p.payment_amount, p.payment_date,
COUNT(m.transaction_id) AS candidate_bank_matches,
SUM(CASE WHEN m.amount_match_type = 'EXACT_AMOUNT'
THEN 1 ELSE 0 END) AS exact_amount_matches,
SUM(CASE WHEN m.amount_match_type IN ('FEE_DEDUCTED', 'FEE_ADDED') 
THEN 1 ELSE 0 END) AS fee_adjusted_matches,
MIN(ABS(m.date_difference)) AS nearest_date_difference,
CASE WHEN p.payment_disposition NOT IN ('AR_CANDIDATE', 'AP_CANDIDATE')THEN 'NOT_ELIGIBLE'
WHEN p.inferred_account_id IS NULL THEN 'MISSING_ACCOUNT'
WHEN COUNT(m.transaction_id) = 0 THEN 'NO_BANK_CANDIDATE'
WHEN SUM(CASE WHEN m.amount_match_type IN ('EXACT_AMOUNT', 'FEE_DEDUCTED', 'FEE_ADDED') 
THEN 1 ELSE 0 END) = 1 THEN 'ONE_AMOUNT_MATCH'
WHEN SUM(CASE WHEN m.amount_match_type IN ('EXACT_AMOUNT', 'FEE_DEDUCTED','FEE_ADDED') 
THEN 1 ELSE 0 END) > 1 THEN 'MULTIPLE_AMOUNT_MATCHES'
ELSE 'DATE_ACCOUNT_ONLY' END AS bank_match_status
FROM tmp_payment_bank_base p
LEFT JOIN tmp_payment_bank_matches m ON p.payment_id = m.payment_id
GROUP BY p.payment_id, p.payment_disposition,
p.inferred_account_id, p.payment_amount, p.payment_date;


-- Q78: Inspect all amount-compatible candidate pairs.
SELECT payment_id, payment_disposition, inferred_account_id, payment_amount, payment_date, 
transaction_id, transaction_amount, transaction_date, transaction_type, amount_match_type,
date_difference, gross_amount_difference, fee_deducted_difference, fee_added_difference
FROM tmp_payment_bank_matches
WHERE amount_match_type <> 'NO_AMOUNT_MATCH'
ORDER BY payment_id, ABS(date_difference), transaction_id;


-- Q79: Payment-level corroboration summary.
SELECT payment_disposition, bank_match_status,
COUNT(*) AS payment_count,
SUM(payment_amount) AS payment_amount
FROM tmp_payment_bank_summary
GROUP BY payment_disposition, bank_match_status
ORDER BY payment_disposition, bank_match_status;


-- Q80: Identify bank transactions not linked to any
-- amount-compatible payment candidate.
SELECT bs.transaction_id, bs.account_id, bs.transaction_amount,
bs.transaction_date, bs.transaction_type,
COUNT(m.payment_id) AS amount_compatible_payment_count
FROM fli_bank_statements bs
LEFT JOIN tmp_payment_bank_matches m ON bs.transaction_id = m.transaction_id
AND m.amount_match_type <> 'NO_AMOUNT_MATCH'
GROUP BY bs.transaction_id, bs.account_id, bs.transaction_amount, 
bs.transaction_date, bs.transaction_type
HAVING COUNT(m.payment_id) = 0
ORDER BY bs.transaction_date, bs.transaction_id;


-- Q81 FIX — Final population and bank corroboration control:
SELECT p.source_payment_rows, p.source_payment_amount, r.candidate_register_rows,
s.one_amount_match, s.multiple_amount_matches, s.no_bank_candidate, s.missing_account,
s.not_eligible, b.source_bank_transactions, m.bank_transactions_with_amount_match
FROM (SELECT COUNT(*) AS source_payment_rows,
ROUND(SUM(amount), 2) AS source_payment_amount
FROM fli_payments) p
CROSS JOIN
(SELECT COUNT(*) AS candidate_register_rows
FROM tmp_payment_bank_base
WHERE payment_disposition IN ('AR_CANDIDATE','AP_CANDIDATE')) r
CROSS JOIN
(SELECT COALESCE(SUM(bank_match_status = 'ONE_AMOUNT_MATCH'), 0) AS one_amount_match,
COALESCE(SUM(bank_match_status = 'MULTIPLE_AMOUNT_MATCHES'), 0) AS multiple_amount_matches,
COALESCE(SUM(bank_match_status = 'NO_BANK_CANDIDATE'), 0) AS no_bank_candidate,
COALESCE(SUM(bank_match_status = 'MISSING_ACCOUNT'), 0) AS missing_account,
COALESCE(SUM(bank_match_status = 'NOT_ELIGIBLE'), 0) AS not_eligible
FROM tmp_payment_bank_summary) s
CROSS JOIN
(SELECT COUNT(*) AS source_bank_transactions
FROM fli_bank_statements) b
CROSS JOIN
(SELECT COUNT(DISTINCT transaction_id) AS bank_transactions_with_amount_match
FROM tmp_payment_bank_matches
WHERE amount_match_type IN ('EXACT_AMOUNT','FEE_DEDUCTED','FEE_ADDED')) m;
--------------------------------------------------------------------------------------------

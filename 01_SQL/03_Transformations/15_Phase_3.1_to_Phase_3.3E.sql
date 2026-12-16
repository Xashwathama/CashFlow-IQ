-------------------- Phase 3.1: AR Aging & Negative Balance Investigation ---------------------
USE cashflow_iq;

-- Query 1 — Establish the AR baseline:
SELECT COUNT(*) AS total_invoice_rows,
COUNT(DISTINCT invoice_id) AS unique_invoices,
SUM(CASE WHEN outstanding_balance > 0 THEN 1 ELSE 0
END) AS positive_outstanding_invoices,
SUM(CASE WHEN outstanding_balance = 0 THEN 1 ELSE 0
END) AS zero_outstanding_invoices,
SUM(CASE WHEN outstanding_balance < 0 THEN 1 ELSE 0
END) AS negative_outstanding_invoices,
ROUND(SUM(outstanding_balance), 2) AS net_outstanding,
ROUND(SUM(CASE WHEN outstanding_balance > 0 THEN outstanding_balance ELSE 0
END), 2) AS positive_outstanding,
ROUND(SUM(CASE WHEN outstanding_balance < 0 THEN outstanding_balance ELSE 0 
END), 2) AS negative_outstanding
FROM v_ar_snapshot_20260630;


-- Query 2 — Investigate all 63 negative balances:
SELECT invoice_id, customer_id, invoice_amount, applied_amount,
outstanding_balance, payment_status, aging_bucket, days_past_due,
ROUND(ABS(outstanding_balance), 2) AS potential_customer_credit,
ROUND(applied_amount - invoice_amount, 2) AS calculated_overpayment
FROM v_ar_snapshot_20260630
WHERE outstanding_balance < 0
ORDER BY outstanding_balance ASC;


-- Query 3 — Determine whether negative balances are concentrated among customers:
SELECT customer_id, COUNT(*) AS negative_invoice_count,
ROUND(SUM(ABS(outstanding_balance)), 2) AS total_customer_credit,
ROUND(AVG(ABS(outstanding_balance)), 2) AS average_credit_per_invoice,
MIN(outstanding_balance) AS largest_negative_balance
FROM v_ar_snapshot_20260630
WHERE outstanding_balance < 0
GROUP BY customer_id
ORDER BY total_customer_credit DESC;


-- Query 4 — Reconstruct exposure classifications:
WITH exposure_check AS (SELECT invoice_id,
outstanding_balance, aging_bucket, days_past_due,
CASE WHEN days_past_due IS NULL THEN 'UNKNOWN'
WHEN days_past_due <= 0 THEN 'NOT DUE'
WHEN days_past_due BETWEEN 1 AND 90 THEN 'OVERDUE'
WHEN days_past_due > 90 THEN '90+ DAYS'
END AS recalculated_exposure_class
FROM v_ar_snapshot_20260630
WHERE outstanding_balance > 0)
SELECT recalculated_exposure_class,
COUNT(*) AS invoice_count,
ROUND(SUM(outstanding_balance), 2) AS outstanding_amount,
ROUND(AVG(days_past_due), 2) AS average_days_past_due
FROM exposure_check
GROUP BY recalculated_exposure_class
ORDER BY CASE recalculated_exposure_class
WHEN 'NOT DUE' THEN 1
WHEN 'OVERDUE' THEN 2
WHEN '90+ DAYS' THEN 3
ELSE 4 END;


-- Query 5 — Find invoices whose aging bucket disagrees with their exposure classification:
WITH exposure_check AS (SELECT invoice_id, customer_id, 
outstanding_balance, aging_bucket, days_past_due,
CASE WHEN days_past_due IS NULL THEN 'UNKNOWN'
WHEN days_past_due <= 0 THEN 'NOT DUE'
WHEN days_past_due BETWEEN 1 AND 90 THEN 'OVERDUE'
WHEN days_past_due > 90 THEN '90+ DAYS'
END AS recalculated_exposure_class
FROM v_ar_snapshot_20260630
WHERE outstanding_balance > 0)
SELECT invoice_id, customer_id, outstanding_balance,
aging_bucket, days_past_due, recalculated_exposure_class
FROM exposure_check
WHERE(aging_bucket = 'NOT DUE' AND recalculated_exposure_class <> 'NOT DUE')
OR(aging_bucket IN ('1-30 DAYS','31-60 DAYS','61-90 DAYS')
AND recalculated_exposure_class <> 'OVERDUE')OR(aging_bucket = '90+ DAYS'
AND recalculated_exposure_class <> '90+ DAYS')
ORDER BY days_past_due;


-- Query 6 — Independently validate due dates:
SELECT s.invoice_id, s.customer_id, i.due_date,
s.days_past_due AS reported_days_past_due,
DATEDIFF('2026-06-30', i.due_date) AS calculated_days_past_due,
s.aging_bucket, s.outstanding_balance
FROM v_ar_snapshot_20260630 s
JOIN v_ar_invoice_clean i ON s.invoice_id = i.invoice_id
WHERE s.outstanding_balance > 0
AND (s.days_past_due IS NULL OR s.days_past_due <>
DATEDIFF('2026-06-30', i.due_date))
ORDER BY s.invoice_id;


-- Query 7 — Check the exact boundary cases:
SELECT days_past_due, aging_bucket,
COUNT(*) AS invoice_count,
ROUND(SUM(outstanding_balance), 2) AS outstanding_amount
FROM v_ar_snapshot_20260630
WHERE outstanding_balance > 0
AND (days_past_due BETWEEN -2 AND 2
OR days_past_due BETWEEN 88 AND 92)
GROUP BY days_past_due, aging_bucket
ORDER BY days_past_due;


-----------------------------------------------------------------------------------------------
-------------------------- Phase 3.2 — Final AR logic investigation ---------------------------
-- Query 1 — Inspect the existing AR views:
SHOW FULL TABLES
WHERE Table_type = 'VIEW';

SHOW CREATE VIEW v_ar_snapshot_20260630;

SHOW CREATE VIEW v_ar_aging_summary;


-- Query 2 — Validate signed days past due:
SELECT COUNT(*) AS total_positive_invoices,
SUM(CASE WHEN DATEDIFF('2026-06-30', i.due_date) < 0
THEN 1 ELSE 0 END) AS future_due_invoices,
SUM(CASE WHEN s.days_past_due = 0
AND DATEDIFF('2026-06-30', i.due_date) < 0
THEN 1 ELSE 0  END) AS future_invoices_clamped_to_zero,
SUM(CASE WHEN s.days_past_due <> DATEDIFF('2026-06-30', i.due_date) 
THEN 1 ELSE 0 END) AS days_past_due_mismatches
FROM v_ar_snapshot_20260630 s
JOIN v_ar_invoice_clean i ON s.invoice_id = i.invoice_id
WHERE s.outstanding_balance > 0;


-- Query 3 — Identify the four 90+ exposure discrepancies:
SELECT invoice_id, customer_id, due_date,
days_past_due, aging_bucket, outstanding_balance
FROM v_ar_snapshot_20260630 s
JOIN v_ar_invoice_clean i USING (invoice_id)
WHERE s.outstanding_balance > 0
AND (DATEDIFF('2026-06-30', i.due_date) > 90
OR s.days_past_due > 90)
ORDER BY due_date;


-- Query 4 — Validate the three day-zero bucket mismatches:
SELECT s.invoice_id,i.due_date, s.days_past_due, 
s.aging_bucket, s.outstanding_balance
FROM v_ar_snapshot_20260630 s
JOIN v_ar_invoice_clean i
USING (invoice_id)
WHERE s.outstanding_balance > 0  
AND DATEDIFF('2026-06-30', i.due_date) = 0
AND s.aging_bucket <> 'NOT DUE';


-----------------------------------------------------------------------------------------------
----------------------- Phase 3.2A — Run the corrected diagnostic batch -----------------------
-- Query 1 — Check the 90-day boundary:
SELECT DATEDIFF('2026-06-30', i.due_date) AS actual_days_past_due,
s.aging_bucket, COUNT(*) AS invoice_count,
ROUND(SUM(s.outstanding_balance), 2) AS outstanding_amount
FROM v_ar_snapshot_20260630 s
JOIN v_ar_invoice_clean i ON s.invoice_id = i.invoice_id
WHERE s.outstanding_balance > 0.01 
AND DATEDIFF('2026-06-30', i.due_date) BETWEEN 85 AND 95
GROUP BY DATEDIFF('2026-06-30', i.due_date), s.aging_bucket
ORDER BY actual_days_past_due, s.aging_bucket;


-- Query 2 — Find invoices whose actual age and stored bucket disagree:
SELECT s.invoice_id, s.customer_id, i.due_date,
DATEDIFF('2026-06-30', i.due_date) AS actual_days_past_due,
s.days_past_due AS stored_days_past_due,
s.aging_bucket AS stored_aging_bucket,
CASE WHEN i.due_date IS NULL THEN 'MISSING DUE DATE'
WHEN i.due_date >= '2026-06-30' THEN 'NOT DUE'
WHEN DATEDIFF('2026-06-30', i.due_date) <= 30 THEN '1-30 DAYS'
WHEN DATEDIFF('2026-06-30', i.due_date) <= 60 THEN '31-60 DAYS'
WHEN DATEDIFF('2026-06-30', i.due_date) <= 90 THEN '61-90 DAYS'
ELSE '90+ DAYS' END AS expected_aging_bucket, s.outstanding_balance
FROM v_ar_snapshot_20260630 s
JOIN v_ar_invoice_clean i ON s.invoice_id = i.invoice_id
WHERE s.outstanding_balance > 0.01 AND s.aging_bucket <>
CASE WHEN i.due_date IS NULL THEN 'MISSING DUE DATE'
WHEN i.due_date >= '2026-06-30' THEN 'NOT DUE'
WHEN DATEDIFF('2026-06-30', i.due_date) <= 30 THEN '1-30 DAYS'
WHEN DATEDIFF('2026-06-30', i.due_date) <= 60 THEN '31-60 DAYS'
WHEN DATEDIFF('2026-06-30', i.due_date) <= 90 THEN '61-90 DAYS'
ELSE '90+ DAYS' END
ORDER BY actual_days_past_due, s.invoice_id;


-- Query 3 — Corrected customer-level discrepancy investigation:
SELECT s.customer_id, COUNT(*) AS invoice_count,
SUM(CASE WHEN DATEDIFF('2026-06-30', i.due_date) > 90 THEN 1
ELSE 0 END) AS actual_90_plus_count,
SUM(CASE WHEN DATEDIFF('2026-06-30', i.due_date) = 90 THEN 1
ELSE 0 END) AS exactly_90_days_count,
ROUND(SUM(s.outstanding_balance), 2) AS total_outstanding
FROM v_ar_snapshot_20260630 s
JOIN v_ar_invoice_clean i ON s.invoice_id = i.invoice_id
WHERE s.outstanding_balance > 0.01 AND DATEDIFF('2026-06-30', i.due_date) >= 85
GROUP BY s.customer_id
ORDER BY actual_90_plus_count DESC, total_outstanding DESC;


-- Query 4 — Compare current versus corrected aging totals:
SELECT 'CURRENT VIEW' AS classification, 
s.aging_bucket, COUNT(*) AS invoice_count,
ROUND(SUM(s.outstanding_balance), 2) AS outstanding_amount
FROM v_ar_snapshot_20260630 s
WHERE s.outstanding_balance > 0.01
GROUP BY s.aging_bucket
UNION ALL
SELECT 'EXPECTED LOGIC' AS classification,
CASE WHEN i.due_date IS NULL THEN 'MISSING DUE DATE'
WHEN i.due_date >= '2026-06-30' THEN 'NOT DUE'
WHEN DATEDIFF('2026-06-30', i.due_date) <= 30 THEN '1-30 DAYS'
WHEN DATEDIFF('2026-06-30', i.due_date) <= 60 THEN '31-60 DAYS'
WHEN DATEDIFF('2026-06-30', i.due_date) <= 90 THEN '61-90 DAYS'
ELSE '90+ DAYS' END AS aging_bucket,
COUNT(*) AS invoice_count,
ROUND(SUM(s.outstanding_balance), 2) AS outstanding_amount
FROM v_ar_snapshot_20260630 s
JOIN v_ar_invoice_clean i ON s.invoice_id = i.invoice_id
WHERE s.outstanding_balance > 0.01
GROUP BY 
CASE WHEN i.due_date IS NULL THEN 'MISSING DUE DATE'
WHEN i.due_date >= '2026-06-30' THEN 'NOT DUE'
WHEN DATEDIFF('2026-06-30', i.due_date) <= 30 THEN '1-30 DAYS'
WHEN DATEDIFF('2026-06-30', i.due_date) <= 60 THEN '31-60 DAYS'
WHEN DATEDIFF('2026-06-30', i.due_date) <= 90 THEN '61-90 DAYS'
ELSE '90+ DAYS' END;


-----------------------------------------------------------------------------------------------
-------------------- Phase 3.2B — Create corrected AR reporting views -------------------------
-- Step 1 — Create corrected snapshot view:
CREATE OR REPLACE VIEW v_ar_snapshot_20260630_v2 AS
SELECT s.invoice_id, s.customer_id, s.customer_name, s.segment, s.invoice_date, 
s.due_date, s.invoice_amount, s.payment_terms_days, s.actual_term_days, s.term_check, 
s.applied_amount, s.outstanding_balance, s.application_count, s.payment_status,
CASE WHEN s.due_date IS NULL THEN 'MISSING DUE DATE'
WHEN s.outstanding_balance < -0.01 THEN 'CUSTOMER CREDIT'
WHEN ABS(s.outstanding_balance) <= 0.01 THEN 'ZERO OUTSTANDING'
WHEN s.due_date >= '2026-06-30' THEN 'NOT DUE'
WHEN DATEDIFF('2026-06-30', s.due_date) <= 30 THEN '1-30 DAYS'
WHEN DATEDIFF('2026-06-30', s.due_date) <= 60 THEN '31-60 DAYS'
WHEN DATEDIFF('2026-06-30', s.due_date) <= 90 THEN '61-90 DAYS'
ELSE '90+ DAYS' END AS aging_bucket,
CASE WHEN s.due_date IS NULL THEN NULL
ELSE DATEDIFF('2026-06-30', s.due_date)
END AS days_past_due
FROM v_ar_snapshot_20260630 s;


-- Step 2 — Create corrected aging summary:
CREATE OR REPLACE VIEW v_ar_aging_summary_v2 AS
SELECT aging_bucket, COUNT(*) AS invoice_count,
ROUND(SUM(outstanding_balance), 2) AS outstanding_amount,
ROUND(AVG(CASE WHEN days_past_due > 0 THEN days_past_due
END), 2) AS average_days_past_due,
SUM(payment_status = 'UNPAID') AS unpaid_invoices,
SUM(payment_status = 'PARTIALLY PAID') AS partially_paid_invoices
FROM v_ar_snapshot_20260630_v2
WHERE outstanding_balance > 0.01
GROUP BY aging_bucket;


-- Step 3 — Validate corrected aging totals:
SELECT aging_bucket, invoice_count, outstanding_amount,
average_days_past_due, unpaid_invoices, partially_paid_invoices
FROM v_ar_aging_summary_v2
ORDER BY CASE aging_bucket
WHEN 'NOT DUE' THEN 1
WHEN '1-30 DAYS' THEN 2
WHEN '31-60 DAYS' THEN 3
WHEN '61-90 DAYS' THEN 4
WHEN '90+ DAYS' THEN 5
WHEN 'MISSING DUE DATE' THEN 6
ELSE 7 END;


-- Step 4 — Validate balance reconciliation:
SELECT 'ORIGINAL' AS source_view,
COUNT(*) AS invoice_count,
ROUND(SUM(invoice_amount), 2) AS invoice_amount,
ROUND(SUM(applied_amount), 2) AS applied_amount,
ROUND(SUM(outstanding_balance), 2) AS outstanding_balance
FROM v_ar_snapshot_20260630
UNION ALL
SELECT 'CORRECTED V2' AS source_view,
COUNT(*) AS invoice_count,
ROUND(SUM(invoice_amount), 2) AS invoice_amount,
ROUND(SUM(applied_amount), 2) AS applied_amount,
ROUND(SUM(outstanding_balance), 2) AS outstanding_balance
FROM v_ar_snapshot_20260630_v2;


-- Step 5 — Validate due-date and balance classifications:
SELECT aging_bucket, COUNT(*) AS invoice_count,
ROUND(SUM(outstanding_balance), 2) AS balance_amount
FROM v_ar_snapshot_20260630_v2
GROUP BY aging_bucket
ORDER BY aging_bucket;


SELECT COUNT(*) AS total_invoices,
SUM(CASE WHEN due_date > '2026-06-30'
AND days_past_due < 0 THEN 1 ELSE 0
END) AS future_due_correctly_signed,
SUM(CASE WHEN due_date = '2026-06-30' AND days_past_due = 0
AND aging_bucket = 'NOT DUE' THEN 1 ELSE 0
END) AS due_today_correctly_classified,
SUM(CASE WHEN outstanding_balance < -0.01
AND aging_bucket = 'CUSTOMER CREDIT' THEN 1 ELSE 0
END) AS customer_credits,
SUM(CASE WHEN ABS(outstanding_balance) <= 0.01
AND aging_bucket = 'ZERO OUTSTANDING' THEN 1 ELSE 0
END) AS zero_balance_invoices
FROM v_ar_snapshot_20260630_v2;



-----------------------------------------------------------------------------------------------
-------------------------- Phase 3.3B: Investigate flagged exceptions -------------------------
USE cashflow_iq;
-- =========================================================
-- PHASE 3.3B — EXCEPTION INVESTIGATION
-- =========================================================

-- Q1. AR: Understand invoice date vs due date exceptions
SELECT COUNT(*) AS invalid_sequence_count,
MIN(DATEDIFF(due_date, invoice_date)) AS minimum_day_difference,
MAX(DATEDIFF(due_date, invoice_date)) AS maximum_day_difference,
ROUND(AVG(DATEDIFF(due_date, invoice_date)), 2) AS average_day_difference
FROM v_ar_invoice_clean
WHERE invoice_date IS NOT NULL
AND due_date IS NOT NULL AND invoice_date > due_date;


-- Q2. AR: Inspect 25 actual invalid date records
SELECT invoice_id, customer_id, invoice_date, due_date,
DATEDIFF(due_date, invoice_date) AS date_difference_days,
invoice_amount
FROM v_ar_invoice_clean
WHERE invoice_date IS NOT NULL
AND due_date IS NOT NULL AND invoice_date > due_date
ORDER BY invoice_date DESC
LIMIT 25;


-- Q3. AR: Group date exceptions by difference
SELECT 
CASE WHEN DATEDIFF(due_date, invoice_date) BETWEEN -30 AND -1 THEN '1-30 DAYS BEFORE INVOICE'
WHEN DATEDIFF(due_date, invoice_date) BETWEEN -60 AND -31 THEN '31-60 DAYS BEFORE INVOICE'
WHEN DATEDIFF(due_date, invoice_date) BETWEEN -90 AND -61 THEN '61-90 DAYS BEFORE INVOICE'
ELSE 'MORE THAN 90 DAYS BEFORE INVOICE'
END AS exception_category,
COUNT(*) AS invoice_count,
ROUND(SUM(invoice_amount), 2) AS invoice_amount
FROM v_ar_invoice_clean
WHERE invoice_date IS NOT NULL
AND due_date IS NOT NULL AND invoice_date > due_date
GROUP BY exception_category
ORDER BY invoice_count DESC;


-- Q4. AR: Check missing and future invoice dates
SELECT COUNT(*) AS total_rows,
SUM(invoice_date IS NULL) AS missing_invoice_dates,
SUM(invoice_date > '2026-06-30') AS after_snapshot_date,
SUM(invoice_date > CURRENT_DATE()) AS after_current_date,
SUM(due_date IS NULL) AS missing_due_dates
FROM v_ar_invoice_clean;


-- Q5. AP: Inspect payment_date_check datatype and values
SHOW COLUMNS FROM v_ap_supplementary_clean
LIKE 'payment_date_check';

SELECT payment_date_check,
COUNT(*) AS row_count
FROM v_ap_supplementary_clean
GROUP BY payment_date_check
ORDER BY row_count DESC
LIMIT 20;


-- Q6. AP: Confirm paid-date completeness by payment status
SELECT payment_status, COUNT(*) AS total_records,
SUM(paid_date IS NOT NULL) AS records_with_paid_date,
SUM(paid_date IS NULL) AS records_without_paid_date
FROM v_ap_supplementary_clean
GROUP BY payment_status;


-- Q7. Financial Ledger: Inspect transaction fees
SELECT payment_id, amount, transaction_fee,
ROUND(transaction_fee / NULLIF(amount, 0) * 100, 2) AS fee_percentage,
CASE WHEN transaction_fee > amount THEN 'FEE EXCEEDS PAYMENT'
ELSE 'NORMAL' END AS fee_check
FROM v_fli_payment_clean
WHERE transaction_fee > amount
ORDER BY fee_percentage DESC;


-- Q8. Financial Ledger: Check negative bank transactions
SELECT * FROM v_fli_bank_statement_clean
WHERE raw_transaction_amount < 0
ORDER BY raw_transaction_amount
LIMIT 30;


-- Q9. Financial Ledger: Check negative adjustments
SELECT * FROM v_fli_adjustment_clean
WHERE adjustment_amount < 0
ORDER BY adjustment_amount
LIMIT 30;


-- Q10. AR: Inspect high-value invoices flagged by IQR
SELECT invoice_id, customer_id, invoice_date, due_date, invoice_amount
FROM v_ar_invoice_clean
WHERE invoice_amount > 156246.675
ORDER BY invoice_amount DESC
LIMIT 30;


-- Q11. AR: Inspect customer-level high exposure
SELECT * FROM v_ar_customer_summary
WHERE total_invoiced > 5976624.451
ORDER BY total_invoiced DESC;


-- Q12. AR: Verify snapshot outstanding distribution
SELECT COUNT(*) AS total_invoices, 
SUM(outstanding_balance = 0) AS zero_balance,
SUM(outstanding_balance > 0.01) AS positive_balance,
SUM(outstanding_balance < -0.01) AS customer_credits,
MIN(outstanding_balance) AS minimum_balance,   
MAX(outstanding_balance) AS maximum_balance
FROM v_ar_snapshot_20260630;



-----------------------------------------------------------------------------------------------
-------------------------- PHASE 3.3C — ROOT-CAUSE INVESTIGATION -------------------------------
-- Q1. Inspect AR invoice view structure
SHOW COLUMNS FROM v_ar_invoice_clean;


-- Q2. Identify AR date exception patterns by invoice month
SELECT DATE_FORMAT(invoice_date, '%Y-%m') AS invoice_month,
COUNT(*) AS exception_count,
MIN(invoice_date) AS earliest_invoice_date,
MAX(invoice_date) AS latest_invoice_date,
MIN(due_date) AS earliest_due_date,
MAX(due_date) AS latest_due_date,
ROUND(AVG(DATEDIFF(due_date, invoice_date)), 2) AS average_days_between_dates
FROM v_ar_invoice_clean
WHERE invoice_date IS NOT NULL
AND due_date IS NOT NULL AND invoice_date > due_date
GROUP BY DATE_FORMAT(invoice_date, '%Y-%m')
ORDER BY invoice_month;


-- Q3. Check whether the same invoice-date anomalies
-- are concentrated around particular due dates
SELECT due_date, COUNT(*) AS exception_count,
MIN(invoice_date) AS earliest_invoice_date,
MAX(invoice_date) AS latest_invoice_date,
ROUND(AVG(DATEDIFF(due_date, invoice_date)), 2) AS average_day_difference
FROM v_ar_invoice_clean
WHERE invoice_date IS NOT NULL
AND due_date IS NOT NULL AND invoice_date > due_date
GROUP BY due_date
ORDER BY exception_count DESC
LIMIT 20;


-- Q4. Inspect records with missing invoice dates
SELECT invoice_id, customer_id, due_date, invoice_amount
FROM v_ar_invoice_clean
WHERE invoice_date IS NULL
LIMIT 30;


-- Q5. Quantify future invoice dates
SELECT CASE WHEN invoice_date <= '2026-06-30' THEN 'ON OR BEFORE SNAPSHOT'
WHEN invoice_date <= '2026-11-22' THEN 'AFTER SNAPSHOT, NOT FUTURE'
ELSE 'AFTER CURRENT DATE' END AS invoice_date_group,
COUNT(*) AS invoice_count,
MIN(invoice_date) AS minimum_date,
MAX(invoice_date) AS maximum_date,
ROUND(SUM(invoice_amount), 2) AS invoice_amount
FROM v_ar_invoice_clean
WHERE invoice_date IS NOT NULL
GROUP BY invoice_date_group
ORDER BY invoice_count DESC;


-- Q6. Transaction fee anomaly summary
SELECT COUNT(*) AS total_payments,
SUM(transaction_fee > amount) AS fees_exceeding_payment,
SUM(transaction_fee = amount) AS fees_equal_payment,
SUM(transaction_fee <= amount) AS fees_not_exceeding_payment,
ROUND(MAX(transaction_fee / NULLIF(amount, 0) * 100), 2) AS maximum_fee_percentage,
ROUND(AVG(transaction_fee / NULLIF(amount, 0) * 100), 2) AS average_fee_percentage
FROM v_fli_payment_clean;


-- Q7. Transaction fee anomaly distribution
SELECT CASE WHEN transaction_fee / NULLIF(amount, 0) > 1
AND transaction_fee / NULLIF(amount, 0) <= 2 THEN '100%-200%'
WHEN transaction_fee / NULLIF(amount, 0) <= 5 THEN '200%-500%'
WHEN transaction_fee / NULLIF(amount, 0) <= 10 THEN '500%-1000%'
ELSE 'ABOVE 1000%' END AS fee_percentage_band,
COUNT(*) AS payment_count
FROM v_fli_payment_clean
WHERE transaction_fee > amount
GROUP BY fee_percentage_band
ORDER BY payment_count DESC;


-- Q8. Bank transaction sign consistency summary
SELECT transaction_type, sign_check,
COUNT(*) AS transaction_count,
ROUND(SUM(raw_transaction_amount), 2) AS signed_amount
FROM v_fli_bank_statement_clean
GROUP BY transaction_type, sign_check
ORDER BY transaction_type, sign_check;


-- Q9. Inspect all bank sign-inconsistent transactions
SELECT transaction_id, account_id, currency, transaction_date,
transaction_type, raw_transaction_amount, sign_check
FROM v_fli_bank_statement_clean
WHERE sign_check = 'SIGN INCONSISTENT'
ORDER BY transaction_date;


-- Q10. Adjustment sign distribution
SELECT amount_sign, COUNT(*) AS adjustment_count,
ROUND(SUM(adjustment_amount), 2) AS signed_adjustment_total
FROM v_fli_adjustment_clean
GROUP BY amount_sign;


-- Q11. Inspect adjustment reasons for negative entries
SELECT adjustment_reason, COUNT(*) AS adjustment_count,
ROUND(SUM(adjustment_amount), 2) AS total_adjustment
FROM v_fli_adjustment_clean
WHERE adjustment_amount < 0
GROUP BY adjustment_reason
ORDER BY adjustment_count DESC;


-- Q12. Analyze positive AR outstanding distribution
-- Excludes zero balances and customer credits.
SELECT COUNT(*) AS positive_balance_invoices,
ROUND(MIN(outstanding_balance), 2) AS minimum_outstanding,
ROUND(AVG(outstanding_balance), 2) AS average_outstanding,
ROUND(MAX(outstanding_balance), 2) AS maximum_outstanding,
ROUND(SUM(outstanding_balance), 2) AS total_positive_outstanding
FROM v_ar_snapshot_20260630
WHERE outstanding_balance > 0.01;


-- Q13. Positive outstanding by broad value bands
SELECT CASE WHEN outstanding_balance <= 10000 THEN '0-10K'
WHEN outstanding_balance <= 50000 THEN '10K-50K'
WHEN outstanding_balance <= 100000 THEN '50K-100K'
WHEN outstanding_balance <= 250000 THEN '100K-250K'
WHEN outstanding_balance <= 500000 THEN '250K-500K'
ELSE 'ABOVE 500K' END AS outstanding_band,
COUNT(*) AS invoice_count,
ROUND(SUM(outstanding_balance), 2) AS total_outstanding
FROM v_ar_snapshot_20260630
WHERE outstanding_balance > 0.01
GROUP BY outstanding_band
ORDER BY MIN(outstanding_balance);


-- Q14. Analyze AR invoice amount distribution
SELECT COUNT(*) AS invoice_count,
ROUND(MIN(invoice_amount), 2) AS minimum_invoice,
ROUND(AVG(invoice_amount), 2) AS average_invoice,
ROUND(MAX(invoice_amount), 2) AS maximum_invoice,
ROUND(SUM(invoice_amount), 2) AS total_invoice_amount
FROM v_ar_invoice_clean;


-- Q15. Invoice amount bands
SELECT CASE WHEN invoice_amount <= 50000 THEN '0-50K'
WHEN invoice_amount <= 100000 THEN '50K-100K'
WHEN invoice_amount <= 250000 THEN '100K-250K'
WHEN invoice_amount <= 500000 THEN '250K-500K'
WHEN invoice_amount <= 1000000 THEN '500K-1M'
ELSE 'ABOVE 1M' END AS invoice_amount_band,
COUNT(*) AS invoice_count,
ROUND(SUM(invoice_amount), 2) AS total_invoice_amount
FROM v_ar_invoice_clean
GROUP BY invoice_amount_band
ORDER BY MIN(invoice_amount);


-- Q16. Check whether currency is available in the AR view
SHOW COLUMNS FROM v_ar_invoice_clean LIKE '%currency%';



----------------------------------------------------------------------------------------------
----------------------- Phase 3.3D — Final source-lineage investigation ----------------------
-- A. Trace the AR date problem:
USE cashflow_iq;

-- Q1. Inspect the exact logic behind the AR invoice view
SHOW CREATE VIEW v_ar_invoice_clean;

-- Q2. Inspect the corrected snapshot view logic
SHOW CREATE VIEW v_ar_snapshot_20260630_v2;

-- Q3. Identify customers with the most invalid invoice/due-date sequences
SELECT customer_id, customer_name,
COUNT(*) AS invalid_invoice_count,
MIN(invoice_date) AS earliest_invoice_date,
MAX(invoice_date) AS latest_invoice_date,
MIN(due_date) AS earliest_due_date,
MAX(due_date) AS latest_due_date,
ROUND(SUM(invoice_amount), 2) AS affected_invoice_amount
FROM v_ar_invoice_clean
WHERE invoice_date > due_date
GROUP BY customer_id, customer_name
ORDER BY invalid_invoice_count DESC
LIMIT 30;

-- Q4. Inspect date patterns by invoice ID range
SELECT LEFT(invoice_id, 10) AS invoice_id_prefix,
COUNT(*) AS invoice_count,
MIN(invoice_date) AS earliest_invoice_date,
MAX(invoice_date) AS latest_invoice_date,
MIN(due_date) AS earliest_due_date,
MAX(due_date) AS latest_due_date,
SUM(invoice_date > due_date) AS invalid_date_count
FROM v_ar_invoice_clean
WHERE invoice_date IS NOT NULL
GROUP BY LEFT(invoice_id, 10)
ORDER BY invoice_id_prefix;

-- Q5. Check the full AR invoice-date distribution
SELECT YEAR(invoice_date) AS invoice_year,
MONTH(invoice_date) AS invoice_month,
COUNT(*) AS invoice_count,
SUM(invoice_date IS NULL) AS missing_invoice_dates,
SUM(invoice_date > due_date) AS invalid_date_sequences,
ROUND(SUM(invoice_amount), 2) AS invoice_amount
FROM v_ar_invoice_clean
GROUP BY YEAR(invoice_date), MONTH(invoice_date)
ORDER BY invoice_year, invoice_month;

-- Q6. Inspect missing invoice-date records across customers
SELECT customer_id, COUNT(*) AS missing_date_count,
MIN(due_date) AS earliest_due_date,
MAX(due_date) AS latest_due_date,
ROUND(SUM(invoice_amount), 2) AS affected_invoice_amount
FROM v_ar_invoice_clean
WHERE invoice_date IS NULL
GROUP BY customer_id
ORDER BY missing_date_count DESC
LIMIT 30;



-- B. Trace payment fee anomalies:
-- Q7. Find the exact view/table containing transaction_fee
SELECT TABLE_NAME, COLUMN_NAME, DATA_TYPE
FROM information_schema.COLUMNS
WHERE TABLE_SCHEMA = DATABASE() AND COLUMN_NAME IN ('transaction_fee', 'amount')
ORDER BY TABLE_NAME, COLUMN_NAME;



-- C. Trace bank transaction signs:
-- Q8. Inspect bank view transformation and sign-check logic
SHOW CREATE VIEW v_fli_bank_statement_clean;

-- Q9. Inspect every bank transaction with an inconsistent sign
SELECT transaction_id, account_id, account_name, account_type, transaction_date, 
transaction_type, raw_transaction_amount, balance_after_transaction, sign_check, data_check
FROM v_fli_bank_statement_clean
WHERE sign_check = 'SIGN INCONSISTENT'
ORDER BY transaction_type, transaction_id;

-- Q10. Check whether bank sign patterns vary by account
SELECT account_id, account_name, transaction_type, sign_check,
COUNT(*) AS transaction_count,
ROUND(SUM(raw_transaction_amount), 2) AS signed_amount
FROM v_fli_bank_statement_clean
GROUP BY account_id, account_name, transaction_type, sign_check
ORDER BY account_id, transaction_type, sign_check;



-- D. Trace financial adjustment signs:
-- Q11. Inspect the adjustment view transformation
SHOW CREATE VIEW v_fli_adjustment_clean;

-- Q12. Check negative adjustment amounts by account and reason
SELECT account_id, account_name, account_type, adjustment_reason,
COUNT(*) AS adjustment_count,
ROUND(SUM(adjustment_amount), 2) AS signed_adjustment_total
FROM v_fli_adjustment_clean
WHERE adjustment_amount < 0
GROUP BY account_id, account_name, account_type, adjustment_reason
ORDER BY ABS(SUM(adjustment_amount)) DESC;



-- E. Establish AR outstanding concentration:
-- Q13. Identify customers holding the largest positive outstanding balances
SELECT customer_id, customer_name, segment,
COUNT(*) AS outstanding_invoice_count,
ROUND(SUM(outstanding_balance), 2) AS positive_outstanding
FROM v_ar_snapshot_20260630_v2
WHERE outstanding_balance > 0
GROUP BY customer_id, customer_name, segment
ORDER BY positive_outstanding DESC
LIMIT 30;

-- Q14. Inspect the largest individual outstanding invoices
SELECT invoice_id, customer_id, customer_name, segment, invoice_date, 
due_date, invoice_amount, applied_amount, outstanding_balance, aging_bucket
FROM v_ar_snapshot_20260630_v2
WHERE outstanding_balance > 0
ORDER BY outstanding_balance DESC
LIMIT 30;



-----------------------------------------------------------------------------------------------
#AFTER FINDING LOT OF MISSING VALUES IN AR 
-- Query 1 — AR invoice-to-snapshot reconciliation:
SELECT CASE WHEN s.invoice_id IS NOT NULL  THEN 'PRESENT IN SNAPSHOT'
ELSE 'NOT PRESENT IN SNAPSHOT' END AS snapshot_status,
COUNT(*) AS total_invoices,
SUM(a.invoice_date IS NULL) AS missing_invoice_dates,
SUM(a.actual_term_days IS NULL) AS missing_actual_terms,
SUM(s.invoice_id IS NOT NULL) AS snapshot_matches
FROM v_ar_invoice_clean a
LEFT JOIN v_ar_snapshot_20260630 s ON a.invoice_id = s.invoice_id
GROUP BY snapshot_status;
# Purpose: Establish whether the missing invoice dates can be recovered or validated through the snapshot population.



-- Query 2 — AP paid-date investigation:
SELECT payment_status,
CASE WHEN paid_date IS NULL THEN 'MISSING PAID DATE'
ELSE 'PAID DATE AVAILABLE' END AS paid_date_status,
COUNT(*) AS record_count,
SUM(amount) AS total_amount
FROM v_ap_supplementary_clean
GROUP BY payment_status, paid_date_status
ORDER BY payment_status, paid_date_status;
# Purpose: Determine whether missing payment dates correspond to unpaid bills or potentially incomplete paid-bill records.


-- Query 3 — Identify the unassigned payment:
SELECT payment_id, amount, payment_date, payment_method, 
invoice_id, bill_id, account_match_check, data_check
FROM v_fli_payment_clean
WHERE invoice_id IS NULL AND bill_id IS NULL;
# Purpose: Identify the exact payment ID, amount and validation status of the unassigned record.



-----------------------------------------------------------------------------------------------
----------------------------- SQL investigation pack 23-11-2026 -------------------------------

-- Q1. Investigate AR invoice date sequences:
-- Q1A: Reconcile AR term-check classifications
SELECT term_check, COUNT(*) AS invoice_count,
SUM(invoice_date IS NULL) AS missing_invoice_dates,
SUM(actual_term_days IS NULL) AS missing_actual_terms,
SUM(actual_term_days < 0) AS negative_actual_terms,
MIN(actual_term_days) AS minimum_actual_term,
MAX(actual_term_days) AS maximum_actual_term
FROM v_ar_invoice_clean
GROUP BY term_check
ORDER BY invoice_count DESC;


-- Q1B: Inspect invalid date sequences
SELECT invoice_id, customer_id, invoice_date, due_date, 
payment_terms_days, actual_term_days, term_check
FROM v_ar_invoice_clean
WHERE term_check = 'INVALID DATE SEQUENCE'
ORDER BY actual_term_days ASC
LIMIT 30;


-- Q1C: Inspect invoices with missing invoice dates
SELECT invoice_id, customer_id, due_date, 
payment_terms_days, actual_term_days, term_check
FROM v_ar_invoice_clean
WHERE invoice_date IS NULL
LIMIT 30;



-- Q2. Investigate negative AR snapshot balances:
-- Q2A: Negative balance summary
SELECT COUNT(*) AS negative_balance_records,
SUM(outstanding_balance) AS total_negative_balance,
MIN(outstanding_balance) AS minimum_balance,
MAX(outstanding_balance) AS maximum_negative_balance
FROM v_ar_snapshot_20260630
WHERE outstanding_balance < 0;


-- Q2B: Inspect negative balances
SELECT invoice_id, customer_id, invoice_amount, applied_amount, 
outstanding_balance, payment_status, aging_bucket, application_count
FROM v_ar_snapshot_20260630
WHERE outstanding_balance < 0
ORDER BY outstanding_balance ASC;


-- Q2C: Reconcile balance against invoice and applied amount
SELECT COUNT(*) AS total_records,
SUM(ABS(outstanding_balance -(invoice_amount - applied_amount)) > 0.01) AS balance_mismatches,
MAX(ABS(outstanding_balance -(invoice_amount - applied_amount))) AS maximum_difference
FROM v_ar_snapshot_20260630;



-- Q3. Investigate bank transaction signs:
-- Q3A: Transaction type and sign classification
SELECT transaction_type, sign_check,
COUNT(*) AS transaction_count,
SUM(raw_transaction_amount) AS total_amount,
MIN(raw_transaction_amount) AS minimum_amount,
MAX(raw_transaction_amount) AS maximum_amount
FROM v_fli_bank_statement_clean
GROUP BY transaction_type, sign_check
ORDER BY transaction_type, sign_check;


-- Q3B: Inspect sign-inconsistent transactions
SELECT transaction_id, account_id, transaction_date, transaction_type,
raw_transaction_amount, balance_after_transaction, sign_check
FROM v_fli_bank_statement_clean
WHERE sign_check = 'SIGN INCONSISTENT'
ORDER BY transaction_date;



-- Q4. Investigate payment account mismatches:
-- Q4A: Account relationship summary
SELECT account_match_check, payment_reference_type,
COUNT(*) AS payment_count,
SUM(amount) AS total_payment_amount
FROM v_fli_payment_clean
GROUP BY account_match_check, payment_reference_type
ORDER BY account_match_check, payment_reference_type;


-- Q4B: Inspect different-account payments
SELECT payment_id, payment_date, payment_method, amount, invoice_id,
invoice_account_id, bill_id, bill_account_id, account_match_check
FROM v_fli_payment_clean
WHERE account_match_check = 'DIFFERENT ACCOUNTS'
ORDER BY payment_id
LIMIT 50;



-- Q5. Investigate adjustment signs:
-- Q5A: Adjustment sign distribution
SELECT amount_sign, COUNT(*) AS adjustment_count,
SUM(adjustment_amount) AS total_adjustment_amount,
MIN(adjustment_amount) AS minimum_amount,
MAX(adjustment_amount) AS maximum_amount
FROM v_fli_adjustment_clean
GROUP BY amount_sign;


-- Q5B: Inspect positive adjustments
SELECT adjustment_id, account_id, adjustment_date,
adjustment_amount, adjustment_reason, amount_sign
FROM v_fli_adjustment_clean
WHERE adjustment_amount > 0
ORDER BY adjustment_amount DESC;


-- Q5C: Inspect negative adjustments
SELECT adjustment_id, account_id, adjustment_date,
adjustment_amount, adjustment_reason, amount_sign
FROM v_fli_adjustment_clean
WHERE adjustment_amount < 0
ORDER BY adjustment_amount ASC;



-----------------------------------------------------------------------------------------------
-- Q1 — Determine whether AR date errors are systematic:
-- Q1D. Find repeated invoice-date and due-date combinations:
SELECT invoice_date, due_date, payment_terms_days, actual_term_days,
COUNT(*) AS invoice_count
FROM v_ar_invoice_clean
WHERE term_check = 'INVALID DATE SEQUENCE'
GROUP BY invoice_date, due_date, payment_terms_days, actual_term_days
ORDER BY invoice_count DESC;


-- Q1E. Inspect the long payment-term distribution:
SELECT actual_term_days, payment_terms_days,
COUNT(*) AS invoice_count,
MIN(invoice_date) AS first_invoice_date,
MAX(invoice_date) AS last_invoice_date
FROM v_ar_invoice_clean
WHERE term_check = 'LONG PAYMENT TERM'
GROUP BY actual_term_days, payment_terms_days
ORDER BY invoice_count DESC;


-- Q1F. Quantify term mismatches:
SELECT payment_terms_days, actual_term_days,
COUNT(*) AS invoice_count,
MIN(invoice_date) AS first_invoice_date,
MAX(invoice_date) AS last_invoice_date
FROM v_ar_invoice_clean
WHERE term_check = 'TERM MISMATCH'
GROUP BY payment_terms_days, actual_term_days
ORDER BY invoice_count DESC;


-- Q1G. Check whether missing dates are concentrated by customer:
SELECT customer_id, COUNT(*) AS total_invoices,
SUM(invoice_date IS NULL) AS missing_invoice_dates,
ROUND(100.0 * SUM(invoice_date IS NULL) / COUNT(*), 2) AS missing_date_percentage
FROM v_ar_invoice_clean
GROUP BY customer_id
HAVING SUM(invoice_date IS NULL) > 0
ORDER BY missing_invoice_dates DESC;



-- Q2 — Determine the nature of negative AR balances:
-- Q2D. Check whether overpayments are concentrated in particular customers:
SELECT customer_id, COUNT(*) AS overpaid_invoice_count,
ROUND(SUM(outstanding_balance), 2) AS total_credit_balance,
ROUND(MIN(outstanding_balance), 2) AS largest_credit_balance
FROM v_ar_snapshot_20260630
WHERE outstanding_balance < 0
GROUP BY customer_id
ORDER BY total_credit_balance ASC;


-- Q2E. Check the distribution of overpayment sizes:
SELECT CASE WHEN outstanding_balance >= -500 THEN '0 TO -500'
WHEN outstanding_balance >= -1000 THEN '-500 TO -1000'
WHEN outstanding_balance >= -5000 THEN '-1000 TO -5000'
WHEN outstanding_balance >= -10000 THEN '-5000 TO -10000'
ELSE 'BELOW -10000' END AS overpayment_band,
COUNT(*) AS invoice_count,
ROUND(SUM(outstanding_balance), 2) AS total_balance
FROM v_ar_snapshot_20260630
WHERE outstanding_balance < 0
GROUP BY overpayment_band
ORDER BY MIN(outstanding_balance);



-- Q3 — Establish the bank sign convention:
-- Q3C. Investigate transfer transaction signs:
SELECT sign_check, COUNT(*) AS transaction_count,
ROUND(SUM(raw_transaction_amount), 2) AS total_amount,
MIN(raw_transaction_amount) AS minimum_amount,
MAX(raw_transaction_amount) AS maximum_amount
FROM v_fli_bank_statement_clean
WHERE transaction_type = 'TRANSFER'
GROUP BY sign_check;


-- Q3D. Check sign classifications by year and transaction type:
SELECT YEAR(transaction_date) AS transaction_year, 
transaction_type, sign_check, COUNT(*) AS transaction_count,
ROUND(SUM(raw_transaction_amount), 2) AS total_amount
FROM v_fli_bank_statement_clean
GROUP BY YEAR(transaction_date), transaction_type, sign_check
ORDER BY transaction_year, transaction_type, sign_check;
    

-- Q4 — Trace the payment-account relationships:
-- Q4C. Identify the unassigned payment:
SELECT * FROM v_fli_payment_clean
WHERE invoice_id IS NULL AND bill_id IS NULL;


-- Q4D. Compare invoice and bill account IDs for dual-linked payments:
SELECT invoice_account_id, bill_account_id,
COUNT(*) AS payment_count,
ROUND(SUM(amount), 2) AS total_payment_amount
FROM v_fli_payment_clean
WHERE invoice_id IS NOT NULL AND bill_id IS NOT NULL
GROUP BY invoice_account_id, bill_account_id
ORDER BY payment_count DESC;


-- Q4E. Inspect the account master:
SELECT * FROM v_fli_account_summary
LIMIT 20;



-- Q5 — Understand adjustment-account concentration:
-- Q5D. Compare adjustment signs by account:
SELECT account_id, COUNT(*) AS adjustment_count,
SUM(adjustment_amount > 0) AS positive_adjustments,
SUM(adjustment_amount < 0) AS negative_adjustments,
ROUND(SUM(adjustment_amount), 2) AS net_adjustment
FROM v_fli_adjustment_clean
GROUP BY account_id
ORDER BY net_adjustment ASC;


-- Q5E — Compare adjustment reasons with adjustment signs:
SELECT adjustment_reason,
COUNT(*) AS adjustment_count,
SUM(CASE WHEN adjustment_amount > 0 THEN 1
ELSE 0 END) AS positive_count,
SUM(CASE WHEN adjustment_amount < 0 THEN 1
ELSE 0 END) AS negative_count,
ROUND(SUM(adjustment_amount), 2) AS net_adjustment,
ROUND(MIN(adjustment_amount), 2) AS minimum_adjustment,
ROUND(MAX(adjustment_amount), 2) AS maximum_adjustment
FROM v_fli_adjustment_clean
GROUP BY adjustment_reason
ORDER BY adjustment_count DESC, adjustment_reason;



-------------- close the remaining root-cause questions --------------
-- Q6 — Are missing AP payment dates legitimate?:
SELECT payment_status, COUNT(*) AS total_records,
SUM(CASE WHEN paid_date IS NULL THEN 1 ELSE 0 END) AS missing_paid_dates,   
SUM(CASE WHEN paid_date IS NOT NULL THEN 1 ELSE 0 END) AS populated_paid_dates,
ROUND(100.0 * SUM(CASE WHEN paid_date IS NULL 
THEN 1 ELSE 0 END)/ COUNT(*), 2) AS missing_percentage
FROM v_ap_supplementary_clean
GROUP BY payment_status
ORDER BY total_records DESC;


-- Q7 — Do dual-linked payments connect different account types or currencies?:
SELECT p.invoice_account_id, 
ia.account_type AS invoice_account_type,
ia.currency AS invoice_currency, p.bill_account_id,
ba.account_type AS bill_account_type, 
ba.currency AS bill_currency,
COUNT(*) AS payment_count,
ROUND(SUM(p.amount), 2) AS total_payment_amount
FROM v_fli_payment_clean p
LEFT JOIN v_fli_account_summary ia ON p.invoice_account_id = ia.account_id
LEFT JOIN v_fli_account_summary ba ON p.bill_account_id = ba.account_id
WHERE p.invoice_id IS NOT NULL AND p.bill_id IS NOT NULL
GROUP BY p.invoice_account_id, ia.account_type, ia.currency, 
p.bill_account_id, ba.account_type, ba.currency
ORDER BY payment_count DESC, total_payment_amount DESC;


-- Q8 — Inspect the transfer records before deciding their sign convention.:
SELECT transaction_id, account_id, transaction_date, transaction_type,
raw_transaction_amount ,balance_after_transaction, sign_check
 FROM v_fli_bank_statement_clean
WHERE transaction_type = 'TRANSFER'
ORDER BY account_id, transaction_date, transaction_id;




---------------------------------------------------------------------------------------------------
----------------------- Phase 3.3D: Payment Allocation Reconciliation ---------------------------
-- Query 1 — Invoice-level payment allocation:
SELECT invoice_id, COUNT(*) AS payment_count,
SUM(amount) AS total_allocated_payment,
MIN(payment_date) AS first_payment_date,
MAX(payment_date) AS last_payment_date,
SUM(transaction_fee) AS total_transaction_fee
FROM fli_payments
WHERE invoice_id IS NOT NULL
GROUP BY invoice_id
HAVING COUNT(*) > 1
ORDER BY total_allocated_payment DESC;


-- Query 2 — Bill-level payment allocation:
SELECT bill_id, COUNT(*) AS payment_count,
SUM(amount) AS total_allocated_payment,
MIN(payment_date) AS first_payment_date,
MAX(payment_date) AS last_payment_date,
SUM(transaction_fee) AS total_transaction_fee
FROM fli_payments
WHERE bill_id IS NOT NULL
GROUP BY bill_id
HAVING COUNT(*) > 1
ORDER BY total_allocated_payment DESC;


-- Query 3 — Dual-linked payment investigation:
SELECT payment_id, invoice_id, bill_id, amount, 
payment_date, transaction_fee, invoice_account_id, bill_account_id,
invoice_currency, bill_currency, account_match_check, linkage_pattern
FROM fli_payments
WHERE invoice_id IS NOT NULL AND bill_id IS NOT NULL
ORDER BY payment_id;


-- Query 4 — Fee anomaly investigation:
SELECT payment_id, amount, transaction_fee,
ROUND(transaction_fee / NULLIF(amount, 0) * 100, 2) AS fee_percentage,
payment_method, payment_reference_type, invoice_id, bill_id
FROM fli_payments
WHERE transaction_fee > amount * 0.10
ORDER BY fee_percentage DESC;


-- Query 5 — Inspect payment 175 and payment 204:
SELECT * FROM fli_payments
WHERE payment_id IN (175, 204);


SHOW COLUMNS FROM fli_sales_invoices; 
SHOW COLUMNS FROM fli_vendor_bills;


-----------------------------------------------------------------------------------------------
-- Step 1 — Invoice payment reconciliation:
-- PHASE 3.3D — Q6: INVOICE PAYMENT RECONCILIATION

WITH invoice_payment_summary AS (SELECT invoice_id,
COUNT(*) AS payment_count,
SUM(amount) AS total_allocated_payment,
SUM(transaction_fee) AS total_transaction_fee,
MIN(payment_date) AS first_payment_date,
MAX(payment_date) AS last_payment_date
FROM fli_payments
WHERE invoice_id IS NOT NULL
GROUP BY invoice_id)
SELECT i.invoice_id, i.account_id,
i.total_amount AS invoice_amount,
COALESCE(p.payment_count, 0) AS payment_count,
COALESCE(p.total_allocated_payment, 0) AS total_allocated_payment,
ROUND(i.total_amount - COALESCE(p.total_allocated_payment, 0),2) AS remaining_balance,
ROUND(COALESCE(p.total_allocated_payment, 0) - i.total_amount,2) AS excess_payment,
COALESCE(p.total_transaction_fee, 0) AS total_transaction_fee,
p.first_payment_date, p.last_payment_date, i.payment_status,

CASE WHEN p.invoice_id IS NULL THEN 'NO PAYMENT'
WHEN p.total_allocated_payment > i.total_amount THEN 'OVERPAID'
WHEN p.total_allocated_payment = i.total_amount THEN 'FULLY PAID'
WHEN p.total_allocated_payment < i.total_amount THEN 'PARTIALLY PAID'
ELSE 'REVIEW' END AS reconciliation_status
FROM fli_sales_invoices i
LEFT JOIN invoice_payment_summary p ON i.invoice_id = p.invoice_id
ORDER BY excess_payment DESC, remaining_balance DESC;


-- Step 2 — Vendor bill payment reconciliation:
-- PHASE 3.3D — Q7: BILL PAYMENT RECONCILIATION

WITH bill_payment_summary AS (SELECT bill_id,
COUNT(*) AS payment_count,
SUM(amount) AS total_allocated_payment,
SUM(transaction_fee) AS total_transaction_fee,
MIN(payment_date) AS first_payment_date,
MAX(payment_date) AS last_payment_date
FROM fli_payments
WHERE bill_id IS NOT NULL
GROUP BY bill_id)
SELECT b.bill_id, b.account_id,
b.amount_due AS bill_amount,
COALESCE(p.payment_count, 0) AS payment_count,
COALESCE(p.total_allocated_payment, 0) AS total_allocated_payment,
ROUND(b.amount_due - COALESCE(p.total_allocated_payment, 0),2) AS remaining_balance,
ROUND(COALESCE(p.total_allocated_payment, 0) - b.amount_due,2) AS excess_payment,
COALESCE(p.total_transaction_fee, 0) AS total_transaction_fee,
p.first_payment_date, p.last_payment_date, b.payment_status,

CASE WHEN p.bill_id IS NULL THEN 'NO PAYMENT'
WHEN p.total_allocated_payment > b.amount_due THEN 'OVERPAID'
WHEN p.total_allocated_payment = b.amount_due THEN 'FULLY PAID'
WHEN p.total_allocated_payment < b.amount_due THEN 'PARTIALLY PAID'
ELSE 'REVIEW' END AS reconciliation_status
FROM fli_vendor_bills b
LEFT JOIN bill_payment_summary p ON b.bill_id = p.bill_id
ORDER BY excess_payment DESC, remaining_balance DESC;


-- Step 3 — Investigate dual-linked payments:
-- PHASE 3.3D — Q8: DUAL-LINKED PAYMENT INVESTIGATION

SELECT p.payment_id, p.invoice_id, p.bill_id,
p.amount, p.payment_date, p.payment_method, p.transaction_fee,
i.account_id AS invoice_account_id, b.account_id AS bill_account_id,
CASE WHEN i.invoice_id IS NULL THEN 'INVOICE NOT FOUND'
WHEN b.bill_id IS NULL THEN 'BILL NOT FOUND'
WHEN i.account_id = b.account_id THEN 'SAME ACCOUNT'
WHEN i.account_id <> b.account_id THEN 'DIFFERENT ACCOUNTS'
ELSE 'ACCOUNT NOT AVAILABLE' END AS account_match_check,
CASE WHEN p.invoice_id IS NOT NULL AND p.bill_id IS NOT NULL THEN 'BOTH LINKED'
WHEN p.invoice_id IS NOT NULL AND p.bill_id IS NULL THEN 'INVOICE ONLY'
WHEN p.invoice_id IS NULL AND p.bill_id IS NOT NULL THEN 'BILL ONLY'
ELSE 'UNASSIGNED' END AS linkage_pattern
FROM fli_payments p
LEFT JOIN fli_sales_invoices i ON p.invoice_id = i.invoice_id
LEFT JOIN fli_vendor_bills b ON p.bill_id = b.bill_id
WHERE p.invoice_id IS NOT NULL AND p.bill_id IS NOT NULL
ORDER BY account_match_check, p.payment_id;


-- Step 4 — Fee anomaly investigation:
-- PHASE 3.3D — Q9: PAYMENT FEE ANOMALY INVESTIGATION

SELECT payment_id, invoice_id, bill_id, amount,
transaction_fee, payment_method, payment_date,
ROUND(transaction_fee / NULLIF(amount, 0) * 100,2) AS fee_percentage,
CASE WHEN transaction_fee > amount THEN 'FEE EXCEEDS PAYMENT'
WHEN transaction_fee > amount * 0.10 THEN 'FEE ABOVE 10%'
WHEN transaction_fee > amount * 0.05 THEN 'FEE ABOVE 5%'
ELSE 'WITHIN INVESTIGATION THRESHOLD' END AS fee_anomaly_status
FROM fli_payments
WHERE transaction_fee > amount * 0.05 OR transaction_fee > amount
ORDER BY fee_percentage DESC;


-- Step 5 — Investigate payment 175 and 204:
-- PHASE 3.3D — Q10: EXTREME PAYMENT CASES

SELECT p.payment_id, p.invoice_id, p.bill_id, p.amount,
p.transaction_fee, p.payment_method, p.payment_date,
i.account_id AS invoice_account_id, i.total_amount AS invoice_total,
b.account_id AS bill_account_id, b.amount_due AS bill_total,
ROUND(p.transaction_fee / NULLIF(p.amount, 0) * 100,2) AS fee_percentage
FROM fli_payments p
LEFT JOIN fli_sales_invoices i ON p.invoice_id = i.invoice_id
LEFT JOIN fli_vendor_bills b ON p.bill_id = b.bill_id
WHERE p.payment_id IN (175, 204);


-- Step 6 — Overall payment allocation control totals:
-- PHASE 3.3D — Q11: PAYMENT ALLOCATION CONTROL TOTALS

SELECT COUNT(*) AS total_payment_records,
COUNT(DISTINCT payment_id) AS unique_payment_count,
SUM(amount) AS total_payment_amount,
SUM(transaction_fee) AS total_transaction_fees,
SUM(CASE WHEN invoice_id IS NOT NULL 
THEN amount ELSE 0 END) AS invoice_linked_amount,
SUM(CASE WHEN bill_id IS NOT NULL
THEN amount ELSE 0 END) AS bill_linked_amount,
SUM(CASE WHEN invoice_id IS NOT NULL AND bill_id IS NOT NULL
THEN amount ELSE 0 END) AS dual_linked_amount,
SUM(CASE WHEN invoice_id IS NULL AND bill_id IS NULL
THEN amount ELSE 0 END) AS unassigned_amount
FROM fli_payments;


-- Step 7 — Confirm payment and account schemas:
-- PHASE 3.3D — Q12: SCHEMA VALIDATION

SHOW COLUMNS FROM fli_payments;

SHOW COLUMNS FROM fli_accounts;

SHOW COLUMNS FROM fli_sales_invoices;

SHOW COLUMNS FROM fli_vendor_bills;


-----------------------------------------------------------------------------------------------
-------------------- Phase 3.3E — Payment allocation root-cause investigation -----------------
-- Q13 — Compare account and currency relationships:
-- PHASE 3.3E — Q13: ACCOUNT AND CURRENCY RELATIONSHIP
SELECT p.payment_id, p.invoice_id, p.bill_id, p.amount,
i.account_id AS invoice_account_id, ia.currency AS invoice_currency,
b.account_id AS bill_account_id, ba.currency AS bill_currency,
CASE WHEN ia.currency IS NULL OR ba.currency IS NULL THEN 'CURRENCY MISSING'
WHEN ia.currency = ba.currency THEN 'SAME CURRENCY'
ELSE 'CURRENCY MISMATCH' END AS currency_check,
CASE WHEN i.account_id = b.account_id THEN 'SAME ACCOUNT'
ELSE 'DIFFERENT ACCOUNTS' END AS account_check
FROM fli_payments p
JOIN fli_sales_invoices i ON p.invoice_id = i.invoice_id
JOIN fli_vendor_bills b ON p.bill_id = b.bill_id
LEFT JOIN fli_accounts ia ON i.account_id = ia.account_id
LEFT JOIN fli_accounts ba ON b.account_id = ba.account_id
ORDER BY p.payment_id;


-- Q14 — Identify the most heavily reused references:
-- PHASE 3.3E — Q14A: INVOICE REFERENCE FREQUENCY
SELECT invoice_id, COUNT(*) AS payment_count,
SUM(amount) AS linked_payment_total,
MIN(amount) AS minimum_payment,
MAX(amount) AS maximum_payment
FROM fli_payments
WHERE invoice_id IS NOT NULL
GROUP BY invoice_id
ORDER BY payment_count DESC, linked_payment_total DESC;


-- PHASE 3.3E — Q14B: BILL REFERENCE FREQUENCY
SELECT bill_id, COUNT(*) AS payment_count,
SUM(amount) AS linked_payment_total,
MIN(amount) AS minimum_payment,
MAX(amount) AS maximum_payment
FROM fli_payments
WHERE bill_id IS NOT NULL
GROUP BY bill_id
ORDER BY payment_count DESC, linked_payment_total DESC;


-- Q15 — Trace suspicious invoice allocations:
-- PHASE 3.3E — Q15: INVOICE OVERPAYMENT TRACE
SELECT p.payment_id, p.invoice_id, p.bill_id, p.amount, p.transaction_fee, p.payment_date,
p.payment_method, i.account_id AS invoice_account_id, i.total_amount AS invoice_total,
i.payment_status, b.account_id AS bill_account_id, b.amount_due AS bill_total
FROM fli_payments p
JOIN fli_sales_invoices i ON p.invoice_id = i.invoice_id
LEFT JOIN fli_vendor_bills b ON p.bill_id = b.bill_id
WHERE p.invoice_id IN (26, 27, 114, 4, 247)
ORDER BY p.invoice_id, p.payment_date, p.payment_id;


-- Q16 — Trace suspicious vendor-bill allocations:
-- PHASE 3.3E — Q16: VENDOR BILL OVERPAYMENT TRACE
SELECT p.payment_id, p.invoice_id, p.bill_id, p.amount, p.transaction_fee, p.payment_date, 
p.payment_method, b.account_id AS bill_account_id, b.amount_due AS bill_total, 
b.payment_status, i.account_id AS invoice_account_id, i.total_amount AS invoice_total
FROM fli_payments p
JOIN fli_vendor_bills b ON p.bill_id = b.bill_id
LEFT JOIN fli_sales_invoices i ON p.invoice_id = i.invoice_id
WHERE p.bill_id IN (42, 109, 43, 123, 139)
ORDER BY p.bill_id, p.payment_date, p.payment_id;


-- Q17 — Inspect source payment records and their linked documents:
-- PHASE 3.3E — Q17: PAYMENT TRACE
SELECT p.*,
i.account_id AS invoice_account_id,
i.total_amount AS invoice_total,
b.account_id AS bill_account_id,
b.amount_due AS bill_total
FROM fli_payments p
LEFT JOIN fli_sales_invoices i ON p.invoice_id = i.invoice_id
LEFT JOIN fli_vendor_bills b ON p.bill_id = b.bill_id
WHERE p.payment_id IN (175, 204, 280, 170, 229)
ORDER BY p.payment_id;



----------------------- Phase 3.3F: Payment allocation integrity validation -------------------
-- Q18 — Exact account and currency relationship summary:
-- Q18: Account and currency relationship summary
SELECT currency_check, account_check,
COUNT(*) AS payment_count,
ROUND(SUM(amount), 2) AS payment_amount,
ROUND(AVG(amount), 2) AS average_payment_amount
FROM ( SELECT p.payment_id, p.amount,
CASE 
WHEN ia.currency IS NULL OR ba.currency IS NULL THEN 'CURRENCY MISSING'
WHEN ia.currency = ba.currency THEN 'SAME CURRENCY'
ELSE 'CURRENCY MISMATCH' END AS currency_check,
CASE
WHEN i.account_id = b.account_id THEN 'SAME ACCOUNT'
ELSE 'DIFFERENT ACCOUNTS' END AS account_check
FROM fli_payments p
JOIN fli_sales_invoices i ON p.invoice_id = i.invoice_id
JOIN fli_vendor_bills b ON p.bill_id = b.bill_id
LEFT JOIN fli_accounts ia ON i.account_id = ia.account_id
LEFT JOIN fli_accounts ba ON b.account_id = ba.account_id) x
GROUP BY currency_check, account_check
ORDER BY payment_count DESC;


-- Q19 — Compare payment amounts against both linked documents:
-- Q19: Payment amount compared with linked document amounts
SELECT p.payment_id, p.amount AS payment_amount, p.invoice_id, 
i.total_amount AS invoice_total, i.account_id AS invoice_account_id, p.bill_id, 
b.amount_due AS bill_total, b.account_id AS bill_account_id,
CASE WHEN i.total_amount IS NULL THEN 'NO INVOICE'
WHEN p.amount > i.total_amount THEN 'PAYMENT ABOVE INVOICE'
WHEN p.amount = i.total_amount THEN 'EQUAL TO INVOICE'
ELSE 'BELOW INVOICE' END AS invoice_amount_check,
CASE WHEN b.amount_due IS NULL THEN 'NO BILL'
WHEN p.amount > b.amount_due THEN 'PAYMENT ABOVE BILL'
WHEN p.amount = b.amount_due THEN 'EQUAL TO BILL'
ELSE 'BELOW BILL' END AS bill_amount_check
FROM fli_payments p
LEFT JOIN fli_sales_invoices i ON p.invoice_id = i.invoice_id
LEFT JOIN fli_vendor_bills b ON p.bill_id = b.bill_id
ORDER BY p.payment_id;


-- Q20 — Payment allocation pattern by reference type:
-- Q20: Compare single-linked and dual-linked payments
SELECT CASE 
WHEN invoice_id IS NOT NULL AND bill_id IS NOT NULL THEN 'DUAL LINKED'
WHEN invoice_id IS NOT NULL AND bill_id IS NULL THEN 'INVOICE ONLY'
WHEN invoice_id IS NULL AND bill_id IS NOT NULL THEN 'BILL ONLY'
ELSE 'UNASSIGNED' END AS reference_type,
COUNT(*) AS payment_count,
ROUND(SUM(amount), 2) AS total_payment_amount,
ROUND(AVG(amount), 2) AS average_payment_amount,
ROUND(SUM(transaction_fee), 2) AS total_transaction_fees
FROM fli_payments
GROUP BY reference_type
ORDER BY payment_count DESC;


-- Q21 — Check whether document payment statuses agree with linked payment records:
-- Q21A: Invoice status versus payment reference existence
SELECT i.payment_status,
CASE WHEN p.invoice_id IS NULL THEN 'NO LINKED PAYMENT'
ELSE 'HAS LINKED PAYMENT' END AS payment_link_status,
COUNT(DISTINCT i.invoice_id) AS invoice_count
FROM fli_sales_invoices i
LEFT JOIN fli_payments p ON i.invoice_id = p.invoice_id
GROUP BY i.payment_status, payment_link_status
ORDER BY i.payment_status, payment_link_status;


-- Q21B: Vendor bill status versus payment reference existence
SELECT b.payment_status,
CASE WHEN p.bill_id IS NULL THEN 'NO LINKED PAYMENT'
ELSE 'HAS LINKED PAYMENT' END AS payment_link_status,
COUNT(DISTINCT b.bill_id) AS bill_count
FROM fli_vendor_bills b
LEFT JOIN fli_payments p ON b.bill_id = p.bill_id
GROUP BY b.payment_status, payment_link_status
ORDER BY b.payment_status, payment_link_status;



-- Q22 — Inspect account records for the two same-account dual links:
-- Q22: Inspect the two same-account dual-linked payments
SELECT p.payment_id, p.amount, p.invoice_id, i.account_id AS invoice_account_id,
ia.currency AS invoice_currency, p.bill_id, b.account_id AS bill_account_id,
ba.currency AS bill_currency, i.total_amount AS invoice_total, b.amount_due AS bill_total
FROM fli_payments p
JOIN fli_sales_invoices i ON p.invoice_id = i.invoice_id
JOIN fli_vendor_bills b ON p.bill_id = b.bill_id
LEFT JOIN fli_accounts ia ON i.account_id = ia.account_id
LEFT JOIN fli_accounts ba ON b.account_id = ba.account_id
WHERE i.account_id = b.account_id
ORDER BY p.payment_id;


-- Q23 — Invoice-level cumulative payment reconciliation:
WITH invoice_payments AS (SELECT invoice_id,
COUNT(*) AS linked_payment_count,
SUM(amount) AS linked_payment_amount
FROM fli_payments
WHERE invoice_id IS NOT NULL
GROUP BY invoice_id)
SELECT i.invoice_id, i.account_id, i.payment_status, i.total_amount AS invoice_total,
COALESCE(ip.linked_payment_count, 0) AS linked_payment_count,
ROUND(COALESCE(ip.linked_payment_amount, 0), 2) AS linked_payment_amount,
ROUND(i.total_amount - COALESCE(ip.linked_payment_amount, 0), 2) AS apparent_balance,
CASE WHEN ip.invoice_id IS NULL THEN 'NO LINKED PAYMENT'
WHEN ip.linked_payment_amount > i.total_amount THEN 'CUMULATIVE PAYMENTS ABOVE INVOICE'
WHEN ip.linked_payment_amount = i.total_amount THEN 'CUMULATIVE PAYMENTS EQUAL INVOICE'
ELSE 'CUMULATIVE PAYMENTS BELOW INVOICE' END AS reconciliation_check
FROM fli_sales_invoices i
LEFT JOIN invoice_payments ip ON i.invoice_id = ip.invoice_id
ORDER BY CASE
WHEN ip.linked_payment_amount > i.total_amount THEN 1
WHEN ip.invoice_id IS NULL THEN 2
ELSE 3 END, apparent_balance;


-- Q24 — Vendor-bill-level cumulative payment reconciliation:
WITH bill_payments AS (SELECT bill_id,
COUNT(*) AS linked_payment_count,
SUM(amount) AS linked_payment_amount
FROM fli_payments
WHERE bill_id IS NOT NULL
GROUP BY bill_id)
SELECT b.bill_id, b.account_id, b.payment_status, b.amount_due AS bill_total,
COALESCE(bp.linked_payment_count, 0) AS linked_payment_count,
ROUND(COALESCE(bp.linked_payment_amount, 0), 2) AS linked_payment_amount,
ROUND(b.amount_due - COALESCE(bp.linked_payment_amount, 0), 2) AS apparent_balance,
CASE WHEN bp.bill_id IS NULL THEN 'NO LINKED PAYMENT'
WHEN bp.linked_payment_amount > b.amount_due THEN 'CUMULATIVE PAYMENTS ABOVE BILL'
WHEN bp.linked_payment_amount = b.amount_due THEN 'CUMULATIVE PAYMENTS EQUAL BILL'
ELSE 'CUMULATIVE PAYMENTS BELOW BILL' END AS reconciliation_check
FROM fli_vendor_bills b
LEFT JOIN bill_payments bp ON b.bill_id = bp.bill_id
ORDER BY
CASE WHEN bp.linked_payment_amount > b.amount_due THEN 1
WHEN bp.bill_id IS NULL THEN 2
ELSE 3 END, apparent_balance;


-- Q25 — Summarize invoice status against cumulative linked amounts:
WITH invoice_payments AS (SELECT invoice_id,
SUM(amount) AS linked_payment_amount
FROM fli_payments
WHERE invoice_id IS NOT NULL
GROUP BY invoice_id),
invoice_checks AS ( SELECT i.invoice_id, i.payment_status, i.total_amount,
COALESCE(ip.linked_payment_amount, 0) AS linked_payment_amount,
CASE WHEN ip.invoice_id IS NULL THEN 'NO LINKED PAYMENT'
WHEN ip.linked_payment_amount > i.total_amount THEN 'ABOVE DOCUMENT TOTAL'
WHEN ip.linked_payment_amount = i.total_amount THEN 'EQUAL TO DOCUMENT TOTAL'
ELSE 'BELOW DOCUMENT TOTAL' END AS amount_check
FROM fli_sales_invoices i
LEFT JOIN invoice_payments ip ON i.invoice_id = ip.invoice_id)
SELECT payment_status, amount_check,
COUNT(*) AS invoice_count,
ROUND(SUM(total_amount), 2) AS invoice_total,
ROUND(SUM(linked_payment_amount), 2) AS linked_payment_total
FROM invoice_checks
GROUP BY payment_status, amount_check
ORDER BY payment_status, amount_check;


-- Q26 — Summarize vendor-bill status against cumulative linked amounts:
WITH bill_payments AS (SELECT bill_id,
SUM(amount) AS linked_payment_amount
FROM fli_payments
WHERE bill_id IS NOT NULL
GROUP BY bill_id),
bill_checks AS ( SELECT b.bill_id, b.payment_status, b.amount_due,
COALESCE(bp.linked_payment_amount, 0) AS linked_payment_amount,
CASE WHEN bp.bill_id IS NULL THEN 'NO LINKED PAYMENT'
WHEN bp.linked_payment_amount > b.amount_due THEN 'ABOVE DOCUMENT TOTAL'
WHEN bp.linked_payment_amount = b.amount_due THEN 'EQUAL TO DOCUMENT TOTAL'
ELSE 'BELOW DOCUMENT TOTAL' END AS amount_check
FROM fli_vendor_bills b
LEFT JOIN bill_payments bp ON b.bill_id = bp.bill_id)
SELECT payment_status, amount_check,
COUNT(*) AS bill_count,
ROUND(SUM(amount_due), 2) AS bill_total,
ROUND(SUM(linked_payment_amount), 2) AS linked_payment_total
FROM bill_checks
GROUP BY payment_status, amount_check
ORDER BY payment_status, amount_check;


-- Q27 — Check repeated invoice–bill reference pairs:
SELECT invoice_id, bill_id, COUNT(*) AS payment_count,
ROUND(SUM(amount), 2) AS combined_payment_amount,
ROUND(AVG(amount), 2) AS average_payment_amount,
MIN(payment_id) AS first_payment_id,
MAX(payment_id) AS last_payment_id
FROM fli_payments
WHERE invoice_id IS NOT NULL AND bill_id IS NOT NULL
GROUP BY invoice_id, bill_id
HAVING COUNT(*) > 1
ORDER BY payment_count DESC, combined_payment_amount DESC;


-- Q28 — Aggregate payment-versus-document amount classifications:
WITH payment_checks AS ( SELECT p.payment_id, p.amount,
CASE WHEN p.invoice_id IS NULL THEN 'NO INVOICE'
WHEN p.amount > i.total_amount THEN 'PAYMENT ABOVE DOCUMENT'
WHEN p.amount = i.total_amount THEN 'EQUAL TO DOCUMENT'
ELSE 'PAYMENT BELOW DOCUMENT' END AS invoice_check,
CASE WHEN p.bill_id IS NULL THEN 'NO BILL'
WHEN p.amount > b.amount_due THEN 'PAYMENT ABOVE DOCUMENT'
WHEN p.amount = b.amount_due THEN 'EQUAL TO DOCUMENT'
ELSE 'PAYMENT BELOW DOCUMENT' END AS bill_check
FROM fli_payments p
LEFT JOIN fli_sales_invoices i ON p.invoice_id = i.invoice_id
LEFT JOIN fli_vendor_bills b ON p.bill_id = b.bill_id),
comparison_summary AS (SELECT 'INVOICE' AS document_type,
invoice_check AS amount_check, payment_id, amount
FROM payment_checks

UNION ALL

SELECT 'VENDOR BILL' AS document_type,
bill_check AS amount_check, payment_id, amount
FROM payment_checks)
SELECT document_type, amount_check, COUNT(*) AS payment_count,
ROUND(SUM(amount), 2) AS payment_amount,
ROUND(AVG(amount), 2) AS average_payment_amount
FROM comparison_summary
GROUP BY document_type, amount_check
ORDER BY document_type, payment_count DESC;


-- Q29 — Transaction fee risk by payment reference type:
WITH payment_fee_checks AS (SELECT payment_id, amount, transaction_fee,
CASE
WHEN invoice_id IS NOT NULL AND bill_id IS NOT NULL THEN 'DUAL LINKED'
WHEN invoice_id IS NOT NULL AND bill_id IS NULL THEN 'INVOICE ONLY'
WHEN invoice_id IS NULL AND bill_id IS NOT NULL THEN 'BILL ONLY'
ELSE 'UNASSIGNED' END AS reference_type,
CASE
WHEN transaction_fee IS NULL THEN 'FEE MISSING'
WHEN amount = 0 THEN 'ZERO PAYMENT AMOUNT'
WHEN transaction_fee > amount THEN 'FEE EXCEEDS PAYMENT'
WHEN transaction_fee / NULLIF(amount, 0) > 0.10 THEN 'FEE ABOVE 10%'
WHEN transaction_fee / NULLIF(amount, 0) > 0.05 THEN 'FEE ABOVE 5%'
ELSE 'FEE AT OR BELOW 5%' END AS fee_check
FROM fli_payments)
SELECT reference_type,fee_check,
COUNT(*) AS payment_count,
ROUND(SUM(amount), 2) AS payment_amount,
ROUND(SUM(transaction_fee), 2) AS total_fees,
ROUND(AVG(transaction_fee), 2) AS average_fee,
ROUND(AVG(transaction_fee / NULLIF(amount, 0)) * 100, 2) AS average_fee_percentage
FROM payment_fee_checks
GROUP BY reference_type, fee_check
ORDER BY reference_type, payment_count DESC;


-- Q30 — Consolidated high-risk payment investigation:
SELECT p.payment_id, p.amount, p.transaction_fee,
ROUND(p.transaction_fee / NULLIF(p.amount, 0) * 100, 2) AS fee_percentage,
p.invoice_id, i.account_id AS invoice_account_id, ia.currency AS invoice_currency,
i.total_amount AS invoice_total, p.bill_id, b.account_id AS bill_account_id,
ba.currency AS bill_currency, b.amount_due AS bill_total,
CASE WHEN p.invoice_id IS NULL AND p.bill_id IS NULL THEN 'UNASSIGNED PAYMENT'
WHEN p.invoice_id IS NOT NULL AND p.bill_id IS NOT NULL AND i.account_id <> b.account_id 
AND ia.currency <> ba.currency THEN 'CROSS-ACCOUNT AND CROSS-CURRENCY'
WHEN p.invoice_id IS NOT NULL AND p.bill_id IS NOT NULL
AND i.account_id <> b.account_id THEN 'CROSS-ACCOUNT DUAL LINK'
WHEN p.invoice_id IS NOT NULL AND p.bill_id IS NOT NULL
AND ia.currency <> ba.currency THEN 'CROSS-CURRENCY DUAL LINK'
WHEN p.transaction_fee > p.amount THEN 'FEE EXCEEDS PAYMENT'
WHEN p.transaction_fee / NULLIF(p.amount, 0) > 0.10 THEN 'FEE ABOVE 10%'
ELSE 'OTHER' END AS risk_category
FROM fli_payments p
LEFT JOIN fli_sales_invoices i ON p.invoice_id = i.invoice_id
LEFT JOIN fli_vendor_bills b ON p.bill_id = b.bill_id
LEFT JOIN fli_accounts ia ON i.account_id = ia.account_id
LEFT JOIN fli_accounts ba ON b.account_id = ba.account_id
WHERE (p.invoice_id IS NULL AND p.bill_id IS NULL)
OR (p.invoice_id IS NOT NULL AND p.bill_id IS NOT NULL
AND (i.account_id <> b.account_id OR ia.currency <> ba.currency))
OR p.transaction_fee > p.amount
OR p.transaction_fee / NULLIF(p.amount, 0) > 0.10
ORDER BY fee_percentage DESC, p.payment_id;



-- Q31 — Final payment-table control totals:
SELECT COUNT(*) AS total_payment_records,
COUNT(DISTINCT payment_id) AS unique_payment_ids,
COUNT(invoice_id) AS invoice_linked_records,
COUNT(bill_id) AS bill_linked_records,
SUM(CASE WHEN invoice_id IS NOT NULL AND bill_id IS NOT NULL
THEN 1 ELSE 0 END) AS dual_linked_records,
SUM(CASE WHEN invoice_id IS NOT NULL AND bill_id IS NULL
THEN 1 ELSE 0 END) AS invoice_only_records,
SUM(CASE WHEN invoice_id IS NULL AND bill_id IS NOT NULL
THEN 1 ELSE 0 END) AS bill_only_records,
SUM(CASE WHEN invoice_id IS NULL AND bill_id IS NULL
THEN 1 ELSE 0 END) AS unassigned_records,
ROUND(SUM(amount), 2) AS total_payment_amount,
ROUND(SUM(transaction_fee), 2) AS total_transaction_fees
FROM fli_payments;
-----------------------------------------------------------------------------------------------

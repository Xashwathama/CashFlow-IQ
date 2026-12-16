----------------------------- PHASE 6.4: FINAL AP REPORTING READINESS -----------------------------

-- Primary source: ap_supplementary
-- Snapshot: 2026-06-30
-- No FLI joins.
-- No fabricated partial-payment balances.
-- No multi-currency consolidation.



-- Q1. CREATE THE CONTROLLED AP REPORTING VIEW
CREATE OR REPLACE VIEW v_ap_invoice_readiness AS
SELECT apid, TRIM(vendor) AS vendor,
UPPER(TRIM(currency)) AS currency,
invoice_date, due_date, paid_date,
amount AS gross_invoice_amount,
UPPER(TRIM(status)) AS status_normalized,
terms, DATE('2026-06-30') AS snapshot_date,

    -- AP reporting classification
CASE WHEN UPPER(TRIM(status)) = 'PAID' THEN 'PAID_STATUS'
WHEN UPPER(TRIM(status)) = 'OPEN' THEN 'OPEN_STATUS_GROSS_PROXY'
WHEN UPPER(TRIM(status)) = 'PARTIAL' THEN 'PARTIAL_BALANCE_UNAVAILABLE'
ELSE 'UNCLASSIFIED_STATUS' END AS ap_reporting_class,

    -- Due date classification
CASE WHEN due_date IS NULL THEN 'MISSING DUE DATE'
WHEN due_date < DATE('2026-06-30') THEN 'OVERDUE'
ELSE 'NOT YET DUE' END AS ap_due_class,

    -- Days past due
CASE WHEN due_date IS NULL THEN NULL
WHEN due_date < DATE('2026-06-30') THEN DATEDIFF(DATE('2026-06-30'),due_date)
ELSE 0 END AS days_past_due,

    -- Open-status gross proxy
CASE WHEN UPPER(TRIM(status)) = 'OPEN' THEN amount
ELSE NULL END AS open_status_gross_proxy,

    -- Partial invoice gross amount.
    -- Explicitly NOT an outstanding balance.
CASE WHEN UPPER(TRIM(status)) = 'PARTIAL' THEN amount
ELSE NULL END AS partial_gross_not_balance,

    -- Overdue open invoice gross proxy
CASE WHEN UPPER(TRIM(status)) = 'OPEN'
AND due_date < DATE('2026-06-30') THEN amount
ELSE NULL END AS overdue_open_gross_proxy,

    -- Overdue partial invoice gross exposure
    -- Not a certified outstanding balance.
CASE WHEN UPPER(TRIM(status)) = 'PARTIAL'
AND due_date < DATE('2026-06-30') THEN amount
ELSE NULL END AS overdue_partial_gross_not_balance,

    -- Data quality flags
CASE
WHEN amount IS NULL THEN 'MISSING AMOUNT'
WHEN amount <= 0 THEN 'NONPOSITIVE AMOUNT'
ELSE 'VALID AMOUNT' END AS amount_quality,
CASE WHEN invoice_date IS NULL THEN 'MISSING INVOICE DATE'
WHEN invoice_date > DATE('2026-06-30') THEN 'FUTURE INVOICE'
ELSE 'DATE AVAILABLE' END AS invoice_date_quality,
CASE WHEN due_date IS NULL THEN 'MISSING DUE DATE'
WHEN invoice_date IS NOT NULL AND due_date < invoice_date THEN 'INVALID DATE SEQUENCE'
ELSE 'DATE SEQUENCE AVAILABLE' END AS due_date_quality,
CASE WHEN UPPER(TRIM(status)) = 'PAID'
AND paid_date IS NULL THEN 'PAID WITHOUT PAID DATE'
WHEN UPPER(TRIM(status)) IN ('OPEN', 'PARTIAL')
AND paid_date IS NOT NULL THEN 'UNPAID STATUS WITH PAID DATE'
WHEN UPPER(TRIM(status)) = 'PAID' THEN 'PAID DATE AVAILABLE'
WHEN UPPER(TRIM(status)) IN ('OPEN', 'PARTIAL') THEN 'UNPAID STATUS'
ELSE 'UNCLASSIFIED' END AS status_date_quality
FROM ap_supplementary;

SELECT * FROM v_ap_invoice_readiness;
-- Q2. AP REPORTING SUMMARY BY CURRENCY AND STATUS
SELECT currency, status_normalized, ap_reporting_class,
COUNT(*) AS invoice_count,
SUM(gross_invoice_amount) AS gross_invoice_amount,
SUM(open_status_gross_proxy) AS open_status_gross_proxy,
SUM(partial_gross_not_balance) AS partial_gross_not_balance,
SUM(overdue_open_gross_proxy) AS overdue_open_gross_proxy,
SUM(overdue_partial_gross_not_balance) AS overdue_partial_gross_not_balance,
SUM(due_date IS NULL) AS missing_due_date_count,
SUM(amount IS NULL) AS missing_amount_count
FROM v_ap_invoice_readiness
GROUP BY currency, status_normalized, ap_reporting_class
ORDER BY currency, status_normalized;


-- Q3. FINAL AP SOURCE RECONCILIATION
SELECT COUNT(*) AS total_invoice_rows,
COUNT(DISTINCT apid) AS distinct_invoice_ids,
SUM(status_normalized = 'PAID') AS paid_invoice_count,
SUM(status_normalized = 'OPEN') AS open_invoice_count,
SUM(status_normalized = 'PARTIAL') AS partial_invoice_count,
SUM(ap_reporting_class = 'UNCLASSIFIED_STATUS') AS unclassified_invoice_count,
SUM(gross_invoice_amount) AS nominal_multicurrency_gross_amount,
SUM(open_status_gross_proxy) AS nominal_open_status_gross_proxy,
SUM(partial_gross_not_balance) AS nominal_partial_gross_not_balance,
SUM(overdue_open_gross_proxy) AS nominal_overdue_open_gross_proxy,
SUM(overdue_partial_gross_not_balance) AS nominal_overdue_partial_gross_not_balance
FROM v_ap_invoice_readiness;


-- Q4. DATA QUALITY EXCEPTION SUMMARY
SELECT 'MISSING AMOUNT' AS exception_type,
COUNT(*) AS exception_count
FROM v_ap_invoice_readiness
WHERE amount_quality = 'MISSING AMOUNT'
UNION ALL
SELECT 'NONPOSITIVE AMOUNT', COUNT(*)
FROM v_ap_invoice_readiness
WHERE amount_quality = 'NONPOSITIVE AMOUNT'
UNION ALL
SELECT 'MISSING INVOICE DATE', COUNT(*)
FROM v_ap_invoice_readiness
WHERE invoice_date_quality = 'MISSING INVOICE DATE'
UNION ALL
SELECT 'FUTURE INVOICE', COUNT(*)
FROM v_ap_invoice_readiness
WHERE invoice_date_quality = 'FUTURE INVOICE'
UNION ALL
SELECT 'MISSING DUE DATE', COUNT(*)
FROM v_ap_invoice_readiness
WHERE due_date_quality = 'MISSING DUE DATE'
UNION ALL
SELECT 'INVALID DATE SEQUENCE', COUNT(*)
FROM v_ap_invoice_readiness
WHERE due_date_quality = 'INVALID DATE SEQUENCE'
UNION ALL
SELECT 'PAID WITHOUT PAID DATE', COUNT(*)
FROM v_ap_invoice_readiness
WHERE status_date_quality = 'PAID WITHOUT PAID DATE'
UNION ALL
SELECT 'UNPAID STATUS WITH PAID DATE', COUNT(*)
FROM v_ap_invoice_readiness
WHERE status_date_quality = 'UNPAID STATUS WITH PAID DATE';


-- Q5. AP AGING DISTRIBUTION BY CURRENCY
SELECT currency, ap_due_class,
CASE
WHEN ap_due_class = 'MISSING DUE DATE' THEN 'EXCEPTION'
WHEN ap_due_class = 'NOT YET DUE' THEN 'CURRENT'
WHEN days_past_due BETWEEN 1 AND 30 THEN '1-30'
WHEN days_past_due BETWEEN 31 AND 60 THEN '31-60'
WHEN days_past_due BETWEEN 61 AND 90 THEN '61-90'
ELSE '90+' END AS aging_bucket,
COUNT(*) AS invoice_count,
SUM(CASE WHEN status_normalized = 'OPEN'
THEN gross_invoice_amount
ELSE 0 END
) AS open_status_gross_proxy,
SUM(CASE WHEN status_normalized = 'PARTIAL'
THEN gross_invoice_amount
ELSE 0 END
) AS partial_gross_not_balance
FROM v_ap_invoice_readiness
WHERE status_normalized IN ('OPEN', 'PARTIAL')
GROUP BY currency, ap_due_class,
CASE
WHEN ap_due_class = 'MISSING DUE DATE' THEN 'EXCEPTION'
WHEN ap_due_class = 'NOT YET DUE' THEN 'CURRENT'
WHEN days_past_due BETWEEN 1 AND 30 THEN '1-30'
WHEN days_past_due BETWEEN 31 AND 60 THEN '31-60'
WHEN days_past_due BETWEEN 61 AND 90 THEN '61-90'
ELSE '90+' END
ORDER BY currency, aging_bucket;


-- Q6. VERIFY VIEW GRAIN AND DUPLICATES
SELECT COUNT(*) AS total_rows,
COUNT(DISTINCT apid) AS distinct_apids,
COUNT(*) - COUNT(DISTINCT apid) AS duplicate_apid_rows
FROM v_ap_invoice_readiness;



---------------------------------------------------------------------------------------------------
----------------------------- PHASE 6.4 FINAL PATCH & CERTIFICATION -------------------------------

-- Q2 FIX: AP REPORTING SUMMARY
-- Corrected: gross_invoice_amount instead of amount
SELECT currency, status_normalized, ap_reporting_class,
COUNT(*) AS invoice_count,
SUM(gross_invoice_amount) AS gross_invoice_amount,
SUM(open_status_gross_proxy) AS open_status_gross_proxy,
SUM(partial_gross_not_balance) AS partial_gross_not_balance,
SUM(overdue_open_gross_proxy) AS overdue_open_gross_proxy,
SUM(overdue_partial_gross_not_balance) AS overdue_partial_gross_not_balance,
SUM(due_date IS NULL) AS missing_due_date_count,
SUM(gross_invoice_amount IS NULL) AS missing_amount_count
FROM v_ap_invoice_readiness
GROUP BY currency, status_normalized, ap_reporting_class
ORDER BY currency, status_normalized;


-- Q7: PAID PAYMENT DATE CHRONOLOGY
-- Check whether paid records are logically consistent.
SELECT COUNT(*) AS paid_invoice_count,
SUM(paid_date IS NULL) AS missing_paid_dates,
SUM(paid_date < invoice_date AND paid_date IS NOT NULL
AND invoice_date IS NOT NULL) AS paid_before_invoice,
SUM(paid_date > due_date AND paid_date IS NOT NULL
AND due_date IS NOT NULL) AS paid_after_due_date,
SUM(paid_date = due_date AND paid_date IS NOT NULL
AND due_date IS NOT NULL) AS paid_on_due_date,
SUM(paid_date < due_date AND paid_date IS NOT NULL
AND due_date IS NOT NULL) AS paid_before_due_date,
MIN(DATEDIFF(paid_date, invoice_date)) AS minimum_days_to_pay,
MAX(DATEDIFF(paid_date, invoice_date)) AS maximum_days_to_pay,
AVG(DATEDIFF(paid_date, invoice_date)) AS average_days_to_pay
FROM v_ap_invoice_readiness
WHERE status_normalized = 'PAID';


-- Q8: FINAL AGING BOUNDARY VALIDATION
SELECT COUNT(*) AS unpaid_invoice_count,
SUM(ap_due_class = 'OVERDUE') AS overdue_invoice_count,
SUM(ap_due_class = 'NOT YET DUE') AS not_yet_due_count,
SUM(ap_due_class = 'MISSING DUE DATE') AS missing_due_date_count,
MIN(days_past_due) AS minimum_days_past_due,
MAX(days_past_due) AS maximum_days_past_due,
SUM(days_past_due BETWEEN 1 AND 30) AS aging_1_30_count,
SUM(days_past_due BETWEEN 31 AND 60) AS aging_31_60_count,
SUM(days_past_due BETWEEN 61 AND 90) AS aging_61_90_count,
SUM(days_past_due > 90) AS aging_90_plus_count
FROM v_ap_invoice_readiness
WHERE status_normalized IN ('OPEN', 'PARTIAL');


-- Q9: FINAL CURRENCY-LEVEL FINANCIAL RECONCILIATION
-- OPEN + PARTIAL + PAID = GROSS INVOICE AMOUNT
SELECT currency,
COUNT(*) AS invoice_count,
SUM(gross_invoice_amount) AS gross_invoice_amount,
SUM(CASE WHEN status_normalized = 'PAID' THEN gross_invoice_amount
ELSE 0 END) AS paid_gross_invoice_amount,
SUM(CASE WHEN status_normalized = 'OPEN' THEN gross_invoice_amount
ELSE 0 END) AS open_status_gross_proxy,
SUM(CASE WHEN status_normalized = 'PARTIAL' THEN gross_invoice_amount
ELSE 0 END) AS partial_gross_not_balance,
SUM(gross_invoice_amount) - SUM(CASE
WHEN status_normalized IN ('PAID', 'OPEN', 'PARTIAL') THEN gross_invoice_amount
ELSE 0 END) AS status_reconciliation_variance
FROM v_ap_invoice_readiness
GROUP BY currency
ORDER BY currency;


-- Q10: FINAL PHASE 6.4 CERTIFICATION CONTROL
SELECT COUNT(*) AS total_rows,
COUNT(DISTINCT apid) AS distinct_ap_ids,
COUNT(*) - COUNT(DISTINCT apid) AS duplicate_ap_ids,
SUM(status_normalized = 'PAID') AS paid_count,
SUM(status_normalized = 'OPEN') AS open_count,
SUM(status_normalized = 'PARTIAL') AS partial_count,
SUM(status_normalized NOT IN ('PAID', 'OPEN', 'PARTIAL')) AS unclassified_count,
SUM(gross_invoice_amount IS NULL) AS missing_amount_count,
SUM(due_date IS NULL) AS missing_due_date_count,
CASE WHEN COUNT(*) = 800
AND COUNT(DISTINCT apid) = 800
AND SUM(status_normalized = 'PAID') = 257
AND SUM(status_normalized = 'OPEN') = 267
AND SUM(status_normalized = 'PARTIAL') = 276
AND SUM(status_normalized NOT IN ('PAID', 'OPEN', 'PARTIAL')) = 0
AND SUM(gross_invoice_amount IS NULL) = 0
AND SUM(due_date IS NULL) = 0
THEN 'STRUCTURAL CERTIFICATION PASSED'
ELSE 'CERTIFICATION REVIEW REQUIRED'
END AS phase_6_4_status
FROM v_ap_invoice_readiness;

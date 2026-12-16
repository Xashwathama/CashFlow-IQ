----------------------- PHASE 6.2 — AP SOURCE SCHEMA DISCOVERY -----------------------------
USE cashflow_iq;

-- Q1: Inspect all AP-related source columns
SELECT TABLE_NAME, COLUMN_NAME, DATA_TYPE, IS_NULLABLE, COLUMN_KEY
FROM INFORMATION_SCHEMA.COLUMNS
WHERE TABLE_SCHEMA = DATABASE() 
AND TABLE_NAME IN ('ap_supplementary','fli_vendor_bills','fli_payments')
ORDER BY TABLE_NAME, ORDINAL_POSITION;


-- Q2: Inspect supplementary AP records
SELECT * FROM ap_supplementary
LIMIT 10;


-- Q3: Inspect vendor bill records
SELECT * FROM fli_vendor_bills
LIMIT 10;


-- Q4: Inspect payments linked to vendor bills
SELECT * FROM fli_payments
WHERE bill_id IS NOT NULL
LIMIT 20;


-- Q5: Check supplementary AP record coverage
SELECT COUNT(*) AS total_ap_records,
COUNT(DISTINCT apid) AS distinct_ap_ids,
SUM(apid IS NULL) AS missing_ap_ids,
SUM(paid_date IS NULL) AS missing_paid_dates
FROM ap_supplementary;

USE cashflow_iq;
---------------------------------------------------------------------------------------------------
----------------------------- PHASE 7.1: BANK MOVEMENT RECONSTRUCTION -----------------------------
-- Snapshot investigation: Existing bank statement records
--
-- Source: fli_bank_statements
-- Grain: One row per transaction_id
--
-- OBJECTIVE:
-- Reconstruct account balance movements independently
-- of unreliable transaction_amount signs and transaction_type.
--
-- IMPORTANT:
-- 1. Never modify source records.
-- 2. Transfers remain separately classified.
-- 3. Do not combine balances across accounts.
-- 4. Do not treat payment records as confirmed settlements.
-- 5. Same-day transaction ordering is flagged as ambiguous.
-- ============================================================


-- Q1. CREATE BANK MOVEMENT RECONSTRUCTION VIEW
CREATE OR REPLACE VIEW v_bank_movement_reconstruction AS
WITH ordered_transactions AS (
SELECT transaction_id, account_id, transaction_amount, transaction_date,
UPPER(TRIM(transaction_type)) AS transaction_type, balance_after_transaction,
LAG(balance_after_transaction) OVER (PARTITION BY account_id
ORDER BY transaction_date, transaction_id) AS previous_balance,
LAG(transaction_id) OVER (PARTITION BY account_id
ORDER BY transaction_date, transaction_id) AS previous_transaction_id,
ROW_NUMBER() OVER (PARTITION BY account_id
ORDER BY transaction_date, transaction_id) AS account_transaction_sequence,
COUNT(*) OVER (PARTITION BY account_id, transaction_date) AS same_day_transaction_count
FROM fli_bank_statements),
movement_calculation AS (SELECT *,
CASE WHEN account_id IS NULL THEN NULL
WHEN previous_balance IS NULL THEN NULL
ELSE balance_after_transaction - previous_balance END AS balance_delta
FROM ordered_transactions)
SELECT transaction_id, account_id, transaction_date, transaction_type, 
transaction_amount, balance_after_transaction, previous_transaction_id, 
previous_balance, balance_delta, account_transaction_sequence, same_day_transaction_count,
    
    -- --------------------------------------------------------
    -- ACTUAL BALANCE MOVEMENT DIRECTION
    -- --------------------------------------------------------
CASE WHEN account_id IS NULL THEN 'MISSING ACCOUNT'
WHEN previous_balance IS NULL THEN 'FIRST OBSERVED TRANSACTION'
WHEN balance_delta > 0 THEN 'BALANCE INCREASED'
WHEN balance_delta < 0 THEN 'BALANCE DECREASED'
ELSE 'BALANCE UNCHANGED' END AS balance_movement,

    -- --------------------------------------------------------
    -- TRANSACTION TYPE VS BALANCE MOVEMENT
    -- Transfers remain unresolved.
    -- --------------------------------------------------------
CASE WHEN account_id IS NULL THEN 'MISSING ACCOUNT'
WHEN previous_balance IS NULL THEN 'NO PREVIOUS BALANCE'
WHEN transaction_type = 'TRANSFER' THEN 'TRANSFER - SEPARATE REVIEW'
WHEN transaction_type = 'DEPOSIT' AND balance_delta > 0 THEN 'CONSISTENT'
WHEN transaction_type = 'DEPOSIT' AND balance_delta < 0 THEN 'INCONSISTENT'
WHEN transaction_type = 'DEPOSIT' AND balance_delta = 0 THEN 'NO BALANCE MOVEMENT'
WHEN transaction_type = 'WITHDRAWAL' AND balance_delta < 0 THEN 'CONSISTENT'
WHEN transaction_type = 'WITHDRAWAL' AND balance_delta > 0 THEN 'INCONSISTENT'
WHEN transaction_type = 'WITHDRAWAL' AND balance_delta = 0 THEN 'NO BALANCE MOVEMENT'
ELSE 'UNCLASSIFIED TRANSACTION TYPE' END AS type_balance_consistency,

    -- --------------------------------------------------------
    -- AMOUNT MAGNITUDE VS BALANCE MOVEMENT
    -- --------------------------------------------------------
CASE WHEN account_id IS NULL THEN 'MISSING ACCOUNT'
WHEN previous_balance IS NULL THEN 'NO PREVIOUS BALANCE'
WHEN transaction_amount IS NULL THEN 'MISSING TRANSACTION AMOUNT'
WHEN ABS(ABS(balance_delta) - ABS(transaction_amount)) <= 0.01 THEN 'MAGNITUDE MATCH'
ELSE 'MAGNITUDE MISMATCH' END AS amount_magnitude_check,

    -- --------------------------------------------------------
    -- RAW AMOUNT SIGN VS OBSERVED BALANCE DIRECTION
    -- --------------------------------------------------------
CASE WHEN account_id IS NULL THEN 'MISSING ACCOUNT'
WHEN previous_balance IS NULL THEN 'NO PREVIOUS BALANCE'
WHEN transaction_amount IS NULL THEN 'MISSING TRANSACTION AMOUNT'
WHEN transaction_amount = 0 OR balance_delta = 0 THEN 'ZERO MOVEMENT'
WHEN SIGN(transaction_amount) = SIGN(balance_delta) THEN 'SIGN ALIGNED'
ELSE 'SIGN CONTRADICTION' END AS amount_sign_check,
        
    -- --------------------------------------------------------
    -- SEQUENCE RELIABILITY
    -- --------------------------------------------------------
CASE WHEN account_id IS NULL THEN 'MISSING ACCOUNT'
WHEN previous_balance IS NULL THEN 'FIRST OBSERVED TRANSACTION'
WHEN same_day_transaction_count > 1 THEN 'SAME DAY ORDER AMBIGUOUS'
ELSE 'SEQUENCE ORDERED BY DATE AND ID' END AS sequence_quality
FROM movement_calculation;


-- Q2. MOVEMENT CLASSIFICATION SUMMARY
SELECT transaction_type, balance_movement, type_balance_consistency,
COUNT(*) AS transaction_count
FROM v_bank_movement_reconstruction
GROUP BY transaction_type, balance_movement, type_balance_consistency
ORDER BY transaction_type, balance_movement;


-- Q3. ACCOUNT-LEVEL BALANCE MOVEMENT SUMMARY
-- No cross-account monetary consolidation.
SELECT account_id, COUNT(*) AS transaction_count,
MIN(transaction_date) AS first_transaction_date,
MAX(transaction_date) AS last_transaction_date,
SUM(balance_movement = 'BALANCE INCREASED') AS balance_increase_count,
SUM(balance_movement = 'BALANCE DECREASED') AS balance_decrease_count,
SUM(balance_movement = 'BALANCE UNCHANGED') AS unchanged_balance_count,
SUM(amount_magnitude_check = 'MAGNITUDE MATCH') AS magnitude_match_count,
SUM(amount_magnitude_check = 'MAGNITUDE MISMATCH') AS magnitude_mismatch_count,
SUM(type_balance_consistency = 'INCONSISTENT') AS type_movement_inconsistency_count,
SUM(sequence_quality = 'SAME DAY ORDER AMBIGUOUS') AS ambiguous_sequence_count
FROM v_bank_movement_reconstruction
WHERE account_id IS NOT NULL
GROUP BY account_id
ORDER BY account_id;


-- Q4. TRANSACTION-LEVEL EXCEPTION REGISTER
SELECT transaction_id, account_id, transaction_date, transaction_type, transaction_amount, 
previous_balance, balance_after_transaction, balance_delta, balance_movement, 
type_balance_consistency, amount_magnitude_check, amount_sign_check, sequence_quality
FROM v_bank_movement_reconstruction
WHERE account_id IS NULL
OR type_balance_consistency = 'INCONSISTENT'
OR type_balance_consistency = 'TRANSFER - SEPARATE REVIEW'
OR amount_magnitude_check = 'MAGNITUDE MISMATCH'
OR amount_sign_check = 'SIGN CONTRADICTION'
OR sequence_quality = 'SAME DAY ORDER AMBIGUOUS'
ORDER BY account_id, transaction_date, transaction_id;


-- Q5. BANK MOVEMENT DATA QUALITY & RECONSTRUCTION QA
SELECT COUNT(*) AS total_bank_transactions,
COUNT(DISTINCT transaction_id) AS distinct_transaction_ids,
COUNT(*) - COUNT(DISTINCT transaction_id) AS duplicate_transaction_ids,
COUNT(DISTINCT account_id) AS distinct_accounts,
SUM(account_id IS NULL) AS missing_account_ids,
SUM(transaction_amount IS NULL) AS missing_transaction_amounts,
SUM(balance_after_transaction IS NULL) AS missing_closing_balances,
SUM(previous_balance IS NULL) AS first_or_unsequenced_transactions,
SUM(balance_movement = 'BALANCE INCREASED') AS balance_increase_count,
SUM(balance_movement = 'BALANCE DECREASED') AS balance_decrease_count,
SUM(balance_movement = 'BALANCE UNCHANGED') AS unchanged_balance_count,
SUM(type_balance_consistency = 'INCONSISTENT') AS transaction_type_inconsistencies,
SUM(amount_magnitude_check = 'MAGNITUDE MATCH') AS magnitude_matches,
SUM(amount_magnitude_check = 'MAGNITUDE MISMATCH') AS magnitude_mismatches,
SUM(amount_sign_check = 'SIGN CONTRADICTION') AS sign_contradictions,
SUM(transaction_type = 'TRANSFER') AS transfer_transactions,
SUM(sequence_quality = 'SAME DAY ORDER AMBIGUOUS') AS ambiguous_sequence_transactions
FROM v_bank_movement_reconstruction;


-- Q6. SAME-DAY TRANSACTION ORDERING EXCEPTIONS
SELECT account_id, transaction_date,
COUNT(*) AS same_day_transaction_count,
MIN(transaction_id) AS first_transaction_id,
MAX(transaction_id) AS last_transaction_id
FROM fli_bank_statements
WHERE account_id IS NOT NULL
GROUP BY account_id, transaction_date
HAVING COUNT(*) > 1
ORDER BY account_id, transaction_date;


-- Q7. FINAL BANK MOVEMENT CLASSIFICATION DISTRIBUTION
SELECT amount_magnitude_check, amount_sign_check, sequence_quality,
COUNT(*) AS transaction_count
FROM v_bank_movement_reconstruction
GROUP BY amount_magnitude_check, amount_sign_check, sequence_quality
ORDER BY amount_magnitude_check, amount_sign_check, sequence_quality;



---------------------------------------------------------------------------------------------------
/* --------------PHASE 7.2 BANK DATA RELIABILITY & CASH MOVEMENT CERTIFICATION --------------------
   SOURCE: v_bank_movement_reconstruction
   OBJECTIVES:
   1. Classify bank movement eligibility.
   2. Preserve transaction amount vs balance delta.
   3. Identify independent exception flags.
   4. Separate transfers from external cash movements.
   5. Produce account and transaction-level QA.
   6. Certify whether bank data supports cash flow reporting.

   NO SOURCE TABLE MODIFICATIONS.
   NO PAYMENT JOINS.
   NO CURRENCY ASSUMPTIONS.
   NO CROSS-ACCOUNT CONSOLIDATION. */

-- Q1. TRANSACTION-LEVEL BANK RELIABILITY CLASSIFICATION
CREATE OR REPLACE VIEW v_bank_reliability_certification AS
SELECT b.*,
-- EXCEPTION FLAGS
CASE WHEN b.sequence_quality = 'FIRST OBSERVED TRANSACTION' THEN 1 
ELSE 0 END AS is_first_observed_transaction,
CASE WHEN b.transaction_type = 'TRANSFER' THEN 1 
ELSE 0 END AS is_transfer,
CASE WHEN b.type_balance_consistency = 'INCONSISTENT' THEN 1 
ELSE 0 END AS is_type_movement_inconsistent,
CASE WHEN b.amount_magnitude_check = 'MAGNITUDE MISMATCH' THEN 1 
ELSE 0 END AS is_magnitude_mismatch,
CASE WHEN b.amount_sign_check = 'SIGN CONTRADICTION' THEN 1 
ELSE 0 END AS is_sign_contradiction,
CASE WHEN b.balance_movement = 'UNCHANGED BALANCE' THEN 1 
ELSE 0 END AS is_unchanged_balance,

-- MOVEMENT DIRECTION FROM OBSERVED BALANCE DELTA
CASE WHEN b.balance_movement = 'BALANCE INCREASED' THEN 'OBSERVED INFLOW'
WHEN b.balance_movement = 'BALANCE DECREASED' THEN 'OBSERVED OUTFLOW'
WHEN b.balance_movement = 'UNCHANGED BALANCE' THEN 'NO OBSERVED MOVEMENT'
ELSE 'UNDETERMINED' END AS observed_balance_direction,

-- TRANSACTION AMOUNT RECONCILIATION
CASE 
WHEN b.sequence_quality = 'FIRST OBSERVED TRANSACTION' THEN 'NOT TESTABLE - NO PREVIOUS BALANCE'
WHEN b.amount_magnitude_check = 'MAGNITUDE MATCH' THEN 'MAGNITUDE MATCH'
WHEN b.amount_magnitude_check = 'MAGNITUDE MISMATCH' THEN 'MAGNITUDE MISMATCH'
ELSE 'UNCLASSIFIED' END AS amount_reconciliation_status,

-- OVERALL MOVEMENT DISPOSITION
CASE WHEN b.sequence_quality = 'FIRST OBSERVED TRANSACTION' 
THEN 'OPENING OBSERVATION - NOT A VERIFIED MOVEMENT'
WHEN b.transaction_type = 'TRANSFER' 
THEN 'TRANSFER - SEPARATE REVIEW'
WHEN b.type_balance_consistency = 'INCONSISTENT' 
THEN 'EXCLUDE - TRANSACTION TYPE INCONSISTENCY'
WHEN b.amount_magnitude_check = 'MAGNITUDE MISMATCH' 
THEN 'QUARANTINE - AMOUNT RECONCILIATION FAILURE'
WHEN b.amount_sign_check = 'SIGN CONTRADICTION'
THEN 'QUARANTINE - SIGN CONTRADICTION'
WHEN b.transaction_type IN ('DEPOSIT', 'WITHDRAWAL')
AND b.type_balance_consistency = 'CONSISTENT'
AND b.amount_magnitude_check = 'MAGNITUDE MATCH'
AND b.amount_sign_check = 'SIGN ALIGNED'
AND b.sequence_quality = 'SEQUENCE ORDERED BY DATE AND ID'
THEN 'ELIGIBLE - RECONCILED EXTERNAL MOVEMENT'
ELSE 'QUARANTINE - UNRESOLVED CLASSIFICATION' END AS bank_movement_disposition,

-- CERTIFIED CASH MOVEMENT AMOUNT
-- Only populated when all validation conditions pass.
-- NULL does NOT mean zero cash flow.
CASE WHEN b.transaction_type IN ('DEPOSIT', 'WITHDRAWAL')
AND b.type_balance_consistency = 'CONSISTENT' AND b.amount_magnitude_check = 'MAGNITUDE MATCH'
AND b.amount_sign_check = 'SIGN ALIGNED' AND b.sequence_quality = 'SEQUENCE ORDERED BY DATE AND ID'
THEN b.transaction_amount ELSE NULL END AS certified_cash_movement_amount,

-- EXCEPTION REASON
CONCAT_WS(' | ', CASE WHEN b.sequence_quality = 'FIRST OBSERVED TRANSACTION' 
THEN 'NO PREVIOUS BALANCE' END,
CASE WHEN b.transaction_type = 'TRANSFER' 
THEN 'TRANSFER REVIEW REQUIRED' END,
CASE WHEN b.type_balance_consistency = 'INCONSISTENT' 
THEN 'TYPE AND BALANCE MOVEMENT INCONSISTENT' END,
CASE WHEN b.amount_magnitude_check = 'MAGNITUDE MISMATCH' 
THEN 'TRANSACTION AMOUNT DOES NOT MATCH BALANCE DELTA' END,
CASE WHEN b.amount_sign_check = 'SIGN CONTRADICTION' 
THEN 'TRANSACTION SIGN CONTRADICTS BALANCE MOVEMENT' END) AS exception_reason
FROM v_bank_movement_reconstruction b;


-- Q2. OVERALL BANK MOVEMENT ELIGIBILITY DISTRIBUTION
SELECT bank_movement_disposition,
COUNT(*) AS transaction_count,
COUNT(DISTINCT account_id) AS affected_accounts,
ROUND(SUM(transaction_amount), 2) AS raw_transaction_amount_total,
ROUND(SUM(balance_delta), 2) AS observed_balance_delta_total,
COUNT(certified_cash_movement_amount) AS certified_movement_count,
ROUND(SUM(certified_cash_movement_amount), 2) AS certified_cash_movement_total
FROM v_bank_reliability_certification
GROUP BY bank_movement_disposition
ORDER BY transaction_count DESC;


-- Q3. TRANSACTION TYPE RELIABILITY
SELECT transaction_type,
COUNT(*) AS transaction_count,
SUM(is_first_observed_transaction) AS first_observed_count,
SUM(is_transfer) AS transfer_count,
SUM(is_type_movement_inconsistent) AS type_inconsistency_count,
SUM(is_magnitude_mismatch) AS magnitude_mismatch_count,
SUM(is_sign_contradiction) AS sign_contradiction_count,
SUM(CASE WHEN bank_movement_disposition ='ELIGIBLE - RECONCILED EXTERNAL MOVEMENT'
THEN 1 ELSE 0 END) AS eligible_movement_count
FROM v_bank_reliability_certification
GROUP BY transaction_type
ORDER BY transaction_type;


-- Q4. ACCOUNT-LEVEL RELIABILITY SCORECARD
SELECT account_id, COUNT(*) AS transaction_count,
MIN(transaction_date) AS first_transaction_date,
MAX(transaction_date) AS last_transaction_date,
SUM(is_first_observed_transaction) AS first_observed_count,
SUM(is_type_movement_inconsistent) AS type_inconsistency_count,
SUM(is_magnitude_mismatch) AS magnitude_mismatch_count,
SUM(is_sign_contradiction) AS sign_contradiction_count,
SUM(is_transfer) AS transfer_count,
SUM(CASE WHEN bank_movement_disposition = 'ELIGIBLE - RECONCILED EXTERNAL MOVEMENT'
THEN 1 ELSE 0 END) AS eligible_movement_count,
ROUND(SUM(transaction_amount), 2) AS raw_transaction_amount_total,
ROUND(SUM(balance_delta), 2) AS observed_balance_delta_total,
ROUND(SUM(certified_cash_movement_amount), 2) AS certified_cash_movement_total,
CASE WHEN SUM(CASE
WHEN bank_movement_disposition ='ELIGIBLE - RECONCILED EXTERNAL MOVEMENT'
THEN 1 ELSE 0 END) = 0
THEN 'NO CERTIFIED MOVEMENTS'
ELSE 'HAS CERTIFIED MOVEMENTS'
END AS account_reliability_status
FROM v_bank_reliability_certification
GROUP BY account_id
ORDER BY account_id;


-- Q5. TRANSACTION-LEVEL EXCEPTION REGISTER
SELECT transaction_id, account_id, transaction_date, transaction_type, transaction_amount, 
previous_balance, balance_after_transaction, balance_delta, observed_balance_direction, 
type_balance_consistency, amount_magnitude_check, amount_sign_check, sequence_quality,
bank_movement_disposition, exception_reason
FROM v_bank_reliability_certification
WHERE bank_movement_disposition <> 'ELIGIBLE - RECONCILED EXTERNAL MOVEMENT'
ORDER BY account_id, transaction_date, transaction_id;


-- Q6. RAW AMOUNT VS OBSERVED BALANCE DELTA
SELECT transaction_type,
COUNT(*) AS transaction_count,
ROUND(SUM(transaction_amount), 2) AS raw_amount_total,
ROUND(SUM(balance_delta), 2) AS observed_balance_delta_total,
ROUND(SUM(ABS(transaction_amount)), 2) AS absolute_raw_amount_total,
ROUND(SUM(ABS(balance_delta)), 2) AS absolute_balance_delta_total,
SUM(CASE WHEN amount_magnitude_check = 'MAGNITUDE MATCH'
THEN 1 ELSE 0 END) AS magnitude_match_count,
SUM(CASE WHEN amount_magnitude_check = 'MAGNITUDE MISMATCH'
THEN 1 ELSE 0 END) AS magnitude_mismatch_count
FROM v_bank_reliability_certification
WHERE sequence_quality = 'SEQUENCE ORDERED BY DATE AND ID'
GROUP BY transaction_type
ORDER BY transaction_type;


-- Q7. BANK DATA CERTIFICATION SUMMARY
SELECT COUNT(*) AS total_transactions,
COUNT(DISTINCT transaction_id) AS distinct_transaction_ids,
COUNT(DISTINCT account_id) AS distinct_accounts,
SUM(is_first_observed_transaction) AS first_observed_transactions,
SUM(is_transfer) AS transfers,
SUM(is_type_movement_inconsistent) AS type_inconsistencies,
SUM(is_magnitude_mismatch) AS magnitude_mismatches,
SUM(is_sign_contradiction) AS sign_contradictions,
SUM(CASE WHEN bank_movement_disposition ='ELIGIBLE - RECONCILED EXTERNAL MOVEMENT'
THEN 1 ELSE 0 END) AS certified_external_movements,
SUM(CASE WHEN bank_movement_disposition ='QUARANTINE - AMOUNT RECONCILIATION FAILURE'
THEN 1 ELSE 0 END) AS amount_quarantine_count,
ROUND(SUM(certified_cash_movement_amount), 2) AS certified_cash_movement_total,
CASE WHEN SUM(CASE WHEN bank_movement_disposition ='ELIGIBLE - RECONCILED EXTERNAL MOVEMENT'
THEN 1 ELSE 0 END) = 0 THEN 'NOT CERTIFIED - NO VALIDATED EXTERNAL MOVEMENTS'
ELSE 'PARTIALLY CERTIFIED - VALIDATED MOVEMENTS ONLY' END AS bank_data_certification_status
FROM v_bank_reliability_certification;


-- Q8. FINAL DATA QUALITY ASSERTIONS
-- PHASE 7.2 — Q8 CORRECTED STRUCTURAL QA
SELECT COUNT(*) AS total_rows,
COUNT(DISTINCT transaction_id) AS distinct_transaction_ids,
COUNT(*) - COUNT(DISTINCT transaction_id) AS duplicate_transaction_ids,
SUM(transaction_amount IS NULL) AS missing_transaction_amounts,
SUM(balance_delta IS NULL) AS missing_balance_deltas,
SUM(bank_movement_disposition IS NULL) AS missing_dispositions,
SUM(exception_reason IS NULL OR TRIM(exception_reason) = '') AS missing_exception_reasons,
SUM(sequence_quality = 'FIRST OBSERVED TRANSACTION'
AND balance_delta IS NULL) AS valid_opening_observations,
SUM(sequence_quality <> 'FIRST OBSERVED TRANSACTION'
AND balance_delta IS NULL) AS unexpected_missing_balance_deltas,
CASE WHEN COUNT(*) = 150 AND COUNT(DISTINCT transaction_id) = 150
AND SUM(transaction_amount IS NULL) = 0 AND SUM(bank_movement_disposition IS NULL) = 0
AND SUM(exception_reason IS NULL OR TRIM(exception_reason) = '') = 0
AND SUM(sequence_quality = 'FIRST OBSERVED TRANSACTION' AND balance_delta IS NULL) = 81
AND SUM(sequence_quality <> 'FIRST OBSERVED TRANSACTION' AND balance_delta IS NULL) = 0
THEN 'STRUCTURAL QA PASSED' ELSE 'STRUCTURAL QA FAILED - INVESTIGATE'
END AS structural_qa_status
FROM v_bank_reliability_certification;



---------------------------------------------------------------------------------------------------
-- PHASE 7.3 FINANCIAL LEDGER EVIDENCE & CASH-FLOW ELIGIBILITY
-- Corrected using actual primary-key columns


-- STEP 1: FINANCIAL ADJUSTMENT EVIDENCE
-- Source PK: adjustment_id
CREATE OR REPLACE VIEW v_ledger_adjustment_evidence AS
SELECT adjustment_id, account_id, adjustment_date, adjustment_amount, adjustment_reason,
CASE WHEN adjustment_amount IS NULL THEN 'MISSING AMOUNT'
WHEN adjustment_amount > 0 THEN 'POSITIVE'
WHEN adjustment_amount < 0 THEN 'NEGATIVE'
ELSE 'ZERO' END AS amount_sign_class,
CASE WHEN adjustment_date IS NULL THEN 'MISSING DATE'
WHEN adjustment_date > CURRENT_DATE() THEN 'FUTURE DATE'
ELSE 'VALID DATE' END AS date_quality,
CASE WHEN adjustment_reason IS NULL
OR TRIM(adjustment_reason) = '' THEN 'MISSING REASON'
ELSE 'REASON PRESENT' END AS reason_quality,
'NOT ESTABLISHED AS CASH MOVEMENT' AS cash_flow_eligibility,
CONCAT_WS('; ',
IF(adjustment_amount IS NULL, 'MISSING AMOUNT', NULL),
IF(adjustment_date IS NULL, 'MISSING DATE', NULL),
IF(adjustment_date > CURRENT_DATE(), 'FUTURE DATE', NULL),
IF(adjustment_reason IS NULL OR TRIM(adjustment_reason) = '',
'MISSING REASON', NULL)) AS exception_reason
FROM fli_financial_adjustments;


-- STEP 2: SALES INVOICE EVIDENCE
-- Source PK: invoice_id
CREATE OR REPLACE VIEW v_ledger_sales_invoice_evidence AS
SELECT invoice_id, account_id, issue_date, total_amount, payment_status,
CASE
WHEN total_amount IS NULL THEN 'MISSING AMOUNT'
WHEN total_amount > 0 THEN 'POSITIVE'
WHEN total_amount < 0 THEN 'NEGATIVE'
ELSE 'ZERO' END AS amount_quality,
CASE
WHEN issue_date IS NULL THEN 'MISSING DATE'
WHEN issue_date > CURRENT_DATE() THEN 'FUTURE DATE'
ELSE 'VALID DATE' END AS date_quality,
CASE WHEN payment_status IS NULL
OR TRIM(payment_status) = '' THEN 'MISSING STATUS'
ELSE 'STATUS PRESENT' END AS status_quality,
'AR ACCRUAL EVIDENCE - NOT CASH RECEIPT' AS cash_flow_eligibility,
CONCAT_WS('; ',
IF(total_amount IS NULL, 'MISSING AMOUNT', NULL),
IF(issue_date IS NULL, 'MISSING ISSUE DATE', NULL),
IF(issue_date > CURRENT_DATE(), 'FUTURE ISSUE DATE', NULL),
IF(payment_status IS NULL OR TRIM(payment_status) = '',
'MISSING PAYMENT STATUS', NULL)) AS exception_reason
FROM fli_sales_invoices;


-- STEP 3: VENDOR BILL EVIDENCE
-- Source PK: bill_id
CREATE OR REPLACE VIEW v_ledger_vendor_bill_evidence AS
SELECT bill_id, account_id, due_date, amount_due, payment_status,
CASE
WHEN amount_due IS NULL THEN 'MISSING AMOUNT'
WHEN amount_due > 0 THEN 'POSITIVE'
WHEN amount_due < 0 THEN 'NEGATIVE'
ELSE 'ZERO' END AS amount_quality,
CASE
WHEN due_date IS NULL THEN 'MISSING DATE'
WHEN due_date > CURRENT_DATE() THEN 'FUTURE DUE DATE'
ELSE 'VALID DATE' END AS date_quality,
CASE
WHEN payment_status IS NULL OR TRIM(payment_status) = '' THEN 'MISSING STATUS'
ELSE 'STATUS PRESENT' END AS status_quality,
'AP ACCRUAL EVIDENCE - NOT CASH PAYMENT' AS cash_flow_eligibility,
CONCAT_WS('; ',
IF(amount_due IS NULL, 'MISSING AMOUNT', NULL),
IF(due_date IS NULL, 'MISSING DUE DATE', NULL),
IF(due_date > CURRENT_DATE(), 'FUTURE DUE DATE', NULL),
IF(payment_status IS NULL OR TRIM(payment_status) = '',
'MISSING PAYMENT STATUS', NULL)) AS exception_reason
FROM fli_vendor_bills;


-- STEP 4: PAYMENT RECORD EVIDENCE
-- Source PK: payment_id
-- Important: Not certified as bank settlement evidence
CREATE OR REPLACE VIEW v_ledger_payment_evidence AS
SELECT payment_id, invoice_id, bill_id, amount, payment_date, payment_method, transaction_fee,
CASE
WHEN invoice_id IS NOT NULL AND bill_id IS NOT NULL THEN 'BOTH INVOICE AND BILL REFERENCES'
WHEN invoice_id IS NOT NULL THEN 'INVOICE ONLY'
WHEN bill_id IS NOT NULL THEN 'BILL ONLY'
ELSE 'NEITHER REFERENCE' END AS linkage_class,
CASE
WHEN amount IS NULL THEN 'MISSING AMOUNT'
WHEN amount > 0 THEN 'POSITIVE'
WHEN amount < 0 THEN 'NEGATIVE'
ELSE 'ZERO' END AS amount_quality,
CASE
WHEN payment_date IS NULL THEN 'MISSING DATE'
WHEN payment_date > CURRENT_DATE() THEN 'FUTURE DATE'
ELSE 'VALID DATE' END AS date_quality,
CASE
WHEN transaction_fee IS NULL THEN 'MISSING FEE'
WHEN transaction_fee < 0 THEN 'NEGATIVE FEE'
WHEN transaction_fee = 0 THEN 'ZERO FEE'
ELSE 'POSITIVE FEE' END AS fee_quality,
CASE
WHEN amount IS NULL OR transaction_fee IS NULL THEN 'NOT TESTABLE'
WHEN amount <= 0 THEN 'NOT TESTABLE - NONPOSITIVE PAYMENT'
WHEN transaction_fee > amount THEN 'FEE EXCEEDS PAYMENT'
ELSE 'FEE DOES NOT EXCEED PAYMENT' END AS fee_vs_payment_check,
'NOT CERTIFIED AS BANK SETTLEMENT EVIDENCE' AS cash_flow_eligibility,
CONCAT_WS('; ',
IF(invoice_id IS NOT NULL AND bill_id IS NOT NULL, 'BOTH INVOICE AND BILL REFERENCES', NULL),
IF(invoice_id IS NULL AND bill_id IS NULL, 'NEITHER INVOICE NOR BILL REFERENCE', NULL),
IF(amount IS NULL, 'MISSING AMOUNT', NULL),
IF(amount <= 0, 'NONPOSITIVE AMOUNT', NULL),
IF(payment_date IS NULL, 'MISSING PAYMENT DATE', NULL),
IF(payment_date > CURRENT_DATE(), 'FUTURE PAYMENT DATE', NULL),
IF(transaction_fee IS NULL, 'MISSING TRANSACTION FEE', NULL),
IF(transaction_fee < 0, 'NEGATIVE TRANSACTION FEE', NULL),
IF(amount > 0 AND transaction_fee > amount,'FEE EXCEEDS PAYMENT',NULL),
IF(payment_method IS NULL OR TRIM(payment_method) = '',
'MISSING PAYMENT METHOD',NULL)) AS exception_reason
FROM fli_payments;


-- STEP 5: Q1-Q4 EVIDENCE VIEW VALIDATION
-- Q1. FINANCIAL ADJUSTMENT EVIDENCE
SELECT * FROM v_ledger_adjustment_evidence
ORDER BY adjustment_id
LIMIT 25;


-- Q2. SALES INVOICE EVIDENCE
SELECT * FROM v_ledger_sales_invoice_evidence
ORDER BY invoice_id
LIMIT 25;


-- Q3. VENDOR BILL EVIDENCE
SELECT * FROM v_ledger_vendor_bill_evidence
ORDER BY bill_id
LIMIT 25;


-- Q4. PAYMENT RECORD EVIDENCE
SELECT * FROM v_ledger_payment_evidence
ORDER BY payment_id
LIMIT 25;


-- Q5. ADJUSTMENT QUALITY SUMMARY
SELECT amount_sign_class, date_quality, reason_quality,
COUNT(*) AS adjustment_count,
SUM(adjustment_amount) AS adjustment_amount_total,
SUM(exception_reason <> '') AS exception_count
FROM v_ledger_adjustment_evidence
GROUP BY amount_sign_class, date_quality, reason_quality
ORDER BY amount_sign_class, date_quality, reason_quality;


-- Q6. SALES INVOICE QUALITY SUMMARY
SELECT amount_quality, date_quality, status_quality,
COUNT(*) AS invoice_count,
SUM(total_amount) AS invoice_amount_total,
SUM(exception_reason <> '') AS exception_count
FROM v_ledger_sales_invoice_evidence
GROUP BY amount_quality, date_quality, status_quality
ORDER BY amount_quality, date_quality, status_quality;


-- Q7. VENDOR BILL QUALITY SUMMARY
SELECT amount_quality, date_quality, status_quality,
COUNT(*) AS bill_count,
SUM(amount_due) AS bill_amount_total,
SUM(exception_reason <> '') AS exception_count
FROM v_ledger_vendor_bill_evidence
GROUP BY amount_quality, date_quality, status_quality
ORDER BY amount_quality, date_quality, status_quality;


-- Q8. PAYMENT LINKAGE AND FEE QUALITY
SELECT linkage_class, amount_quality, date_quality, fee_quality, fee_vs_payment_check,
COUNT(*) AS payment_count,
SUM(amount) AS payment_amount_total,
SUM(transaction_fee) AS transaction_fee_total,
SUM(exception_reason <> '') AS exception_count
FROM v_ledger_payment_evidence
GROUP BY linkage_class, amount_quality, date_quality, fee_quality, fee_vs_payment_check
ORDER BY linkage_class, amount_quality, date_quality;


-- Q9. PAYMENT EXCEPTION REGISTER
SELECT payment_id, invoice_id, bill_id, amount, payment_date, payment_method, transaction_fee, 
linkage_class, amount_quality, date_quality, fee_quality, fee_vs_payment_check, exception_reason
FROM v_ledger_payment_evidence
WHERE exception_reason <> ''
ORDER BY payment_id;


-- Q10. ADJUSTMENT EXCEPTION REGISTER
SELECT adjustment_id, account_id, adjustment_date, adjustment_amount, adjustment_reason,
amount_sign_class, date_quality, reason_quality, exception_reason
FROM v_ledger_adjustment_evidence
WHERE exception_reason <> ''
ORDER BY adjustment_id;


-- Q11. CROSS-SOURCE STRUCTURAL INVENTORY
-- Counts only. No joins or cross-source amount aggregation.
SELECT 'FINANCIAL ADJUSTMENTS' AS source_name,
COUNT(*) AS source_rows,
COUNT(DISTINCT adjustment_id) AS distinct_primary_keys,
COUNT(*) - COUNT(DISTINCT adjustment_id) AS duplicate_primary_keys,
SUM(adjustment_id IS NULL) AS missing_primary_keys,
SUM(adjustment_amount IS NULL) AS missing_amounts,
SUM(adjustment_date IS NULL) AS missing_dates
FROM fli_financial_adjustments
UNION ALL
SELECT 'SALES INVOICES', COUNT(*),
COUNT(DISTINCT invoice_id),
COUNT(*) - COUNT(DISTINCT invoice_id),
SUM(invoice_id IS NULL),
SUM(total_amount IS NULL),
SUM(issue_date IS NULL)
FROM fli_sales_invoices
UNION ALL
SELECT 'VENDOR BILLS', COUNT(*),
COUNT(DISTINCT bill_id),
COUNT(*) - COUNT(DISTINCT bill_id),
SUM(bill_id IS NULL),
SUM(amount_due IS NULL),
SUM(due_date IS NULL)
FROM fli_vendor_bills
UNION ALL
SELECT 'PAYMENTS', COUNT(*),
COUNT(DISTINCT payment_id),
COUNT(*) - COUNT(DISTINCT payment_id),
SUM(payment_id IS NULL),
SUM(amount IS NULL),
SUM(payment_date IS NULL)
FROM fli_payments;


-- Q12. FINAL PHASE 7.3 EVIDENCE READINESS SUMMARY
SELECT 'FINANCIAL ADJUSTMENTS' AS source_name, COUNT(*) AS total_records,
SUM(exception_reason <> '') AS records_with_exceptions,
SUM(exception_reason = '') AS records_without_flagged_exceptions,
'NOT ESTABLISHED AS CASH MOVEMENT' AS cash_flow_conclusion
FROM v_ledger_adjustment_evidence
UNION ALL
SELECT 'SALES INVOICES', COUNT(*), SUM(exception_reason <> ''),
SUM(exception_reason = ''), 'AR ACCRUAL ONLY - NOT CASH RECEIPT'
FROM v_ledger_sales_invoice_evidence
UNION ALL
SELECT 'VENDOR BILLS', COUNT(*), SUM(exception_reason <> ''),
SUM(exception_reason = ''), 'AP ACCRUAL ONLY - NOT CASH PAYMENT'
FROM v_ledger_vendor_bill_evidence
UNION ALL
SELECT 'PAYMENTS', COUNT(*), SUM(exception_reason <> ''),
SUM(exception_reason = ''), 'NOT CERTIFIED AS BANK SETTLEMENT EVIDENCE'
FROM v_ledger_payment_evidence;

-- FINAL VIEW EXISTENCE CHECK
SELECT TABLE_NAME, TABLE_TYPE
FROM INFORMATION_SCHEMA.TABLES
WHERE TABLE_SCHEMA = 'cashflow_iq' AND TABLE_NAME IN ('v_ledger_adjustment_evidence',
'v_ledger_sales_invoice_evidence','v_ledger_vendor_bill_evidence','v_ledger_payment_evidence')
ORDER BY TABLE_NAME;



---------------------------------------------------------------------------------------------------
-- Phase 7.3 — Schema correction --
SELECT TABLE_NAME, ORDINAL_POSITION, COLUMN_NAME, COLUMN_TYPE, IS_NULLABLE, COLUMN_KEY
FROM INFORMATION_SCHEMA.COLUMNS
WHERE TABLE_SCHEMA = 'cashflow_iq' AND TABLE_NAME IN ( 'fli_financial_adjustments',
'fli_sales_invoices','fli_vendor_bills','fli_payments')
ORDER BY TABLE_NAME, ORDINAL_POSITION;

SELECT TABLE_NAME, COLUMN_NAME AS PRIMARY_KEY_COLUMN, COLUMN_TYPE
FROM INFORMATION_SCHEMA.COLUMNS
WHERE TABLE_SCHEMA = 'cashflow_iq' AND TABLE_NAME IN ('fli_financial_adjustments',
'fli_sales_invoices','fli_vendor_bills','fli_payments') AND COLUMN_KEY = 'PRI'
ORDER BY TABLE_NAME;



---------------------------------------------------------------------------------------------------
----------------- PHASE 7.4 PAYMENT REFERENCE INTEGRITY & ALLOCATION AMBIGUITY --------------------

-- STEP 1: PAYMENT-TO-INVOICE / PAYMENT-TO-BILL REFERENCE CHECK
-- Joins are used ONLY to test whether referenced IDs exist.
-- No amount matching or settlement inference is performed.

CREATE OR REPLACE VIEW v_payment_reference_integrity AS
SELECT p.payment_id, p.invoice_id, p.bill_id, p.amount AS payment_amount,
p.payment_date, p.transaction_fee,
CASE WHEN p.invoice_id IS NOT NULL AND p.bill_id IS NOT NULL
THEN 'BOTH REFERENCES'
WHEN p.invoice_id IS NOT NULL AND p.bill_id IS NULL
THEN 'INVOICE ONLY'
WHEN p.invoice_id IS NULL AND p.bill_id IS NOT NULL 
THEN 'BILL ONLY'
ELSE 'NEITHER REFERENCE' END AS linkage_class,
CASE WHEN p.invoice_id IS NULL THEN 'NOT APPLICABLE'
WHEN si.invoice_id IS NOT NULL THEN 'INVOICE EXISTS'
ELSE 'INVOICE ID NOT FOUND' END AS invoice_reference_check,
CASE WHEN p.bill_id IS NULL THEN 'NOT APPLICABLE'
WHEN vb.bill_id IS NOT NULL THEN 'BILL EXISTS'
ELSE 'BILL ID NOT FOUND' END AS bill_reference_check,
CASE WHEN p.invoice_id IS NULL AND p.bill_id IS NULL
THEN 'NO REFERENCE PROVIDED'
WHEN p.invoice_id IS NOT NULL AND p.bill_id IS NOT NULL
AND si.invoice_id IS NOT NULL AND vb.bill_id IS NOT NULL
THEN 'BOTH REFERENCES EXIST - ALLOCATION AMBIGUOUS'
WHEN p.invoice_id IS NOT NULL AND p.bill_id IS NOT NULL
AND si.invoice_id IS NULL AND vb.bill_id IS NULL
THEN 'BOTH REFERENCED IDS NOT FOUND'
WHEN p.invoice_id IS NOT NULL AND p.bill_id IS NOT NULL
AND si.invoice_id IS NULL THEN 'INVOICE REFERENCE NOT FOUND'
WHEN p.invoice_id IS NOT NULL AND p.bill_id IS NOT NULL
AND vb.bill_id IS NULL THEN 'BILL REFERENCE NOT FOUND'
WHEN p.invoice_id IS NOT NULL AND p.bill_id IS NULL
AND si.invoice_id IS NOT NULL THEN 'INVOICE REFERENCE EXISTS'
WHEN p.invoice_id IS NOT NULL AND p.bill_id IS NULL
THEN 'INVOICE REFERENCE NOT FOUND'
WHEN p.bill_id IS NOT NULL AND p.invoice_id IS NULL
AND vb.bill_id IS NOT NULL THEN 'BILL REFERENCE EXISTS'
WHEN p.bill_id IS NOT NULL AND p.invoice_id IS NULL
THEN 'BILL REFERENCE NOT FOUND'
ELSE 'REVIEW REQUIRED' END AS reference_integrity_class,
CASE WHEN p.invoice_id IS NULL AND p.bill_id IS NULL 
THEN 'NO REFERENCE'
WHEN p.invoice_id IS NOT NULL AND p.bill_id IS NOT NULL 
THEN 'DUAL REFERENCE - DO NOT ALLOCATE AUTOMATICALLY'
WHEN p.invoice_id IS NOT NULL AND si.invoice_id IS NULL
THEN 'ORPHAN INVOICE REFERENCE'
WHEN p.bill_id IS NOT NULL AND vb.bill_id IS NULL 
THEN 'ORPHAN BILL REFERENCE'
ELSE 'SINGLE EXISTING REFERENCE - NOT SETTLEMENT PROOF' END AS allocation_review_status
FROM fli_payments p
LEFT JOIN fli_sales_invoices si ON p.invoice_id = si.invoice_id
LEFT JOIN fli_vendor_bills vb ON p.bill_id = vb.bill_id;

SELECT * FROM fli_payments;


-- STEP 2: INVOICE REFERENCE FREQUENCY
-- Multiple payments per invoice are not automatically errors.
CREATE OR REPLACE VIEW v_payment_invoice_reference_frequency AS
SELECT invoice_id,
COUNT(*) AS payment_reference_count,
COUNT(DISTINCT payment_id) AS distinct_payment_count,
MIN(payment_date) AS first_payment_reference_date,
MAX(payment_date) AS last_payment_reference_date
FROM fli_payments
WHERE invoice_id IS NOT NULL
GROUP BY invoice_id;


-- STEP 3: BILL REFERENCE FREQUENCY
-- Multiple payments per bill are not automatically errors.
CREATE OR REPLACE VIEW v_payment_bill_reference_frequency AS
SELECT bill_id, COUNT(*) AS payment_reference_count,
COUNT(DISTINCT payment_id) AS distinct_payment_count,
MIN(payment_date) AS first_payment_reference_date,
MAX(payment_date) AS last_payment_reference_date
FROM fli_payments
WHERE bill_id IS NOT NULL
GROUP BY bill_id;


-- STEP 4: PAYMENT REFERENCE EXCEPTION REGISTER
-- Includes ambiguous, missing and absent references.
CREATE OR REPLACE VIEW v_payment_reference_exceptions AS
SELECT * FROM v_payment_reference_integrity
WHERE reference_integrity_class NOT IN ('INVOICE REFERENCE EXISTS', 'BILL REFERENCE EXISTS');


-- STEP 5: EXECUTE VALIDATION QUERIES Q1-Q8
-- Q1. REFERENCE INTEGRITY SUMMARY
SELECT reference_integrity_class,
COUNT(*) AS payment_count,
COUNT(DISTINCT payment_id) AS distinct_payment_count
FROM v_payment_reference_integrity
GROUP BY reference_integrity_class
ORDER BY payment_count DESC;


-- Q2. LINKAGE CLASS VS REFERENCE EXISTENCE
SELECT linkage_class, invoice_reference_check, bill_reference_check, COUNT(*) AS payment_count
FROM v_payment_reference_integrity
GROUP BY linkage_class, invoice_reference_check, bill_reference_check
ORDER BY payment_count DESC;


-- Q3. FULL REFERENCE EXCEPTION REGISTER
SELECT * FROM v_payment_reference_exceptions
ORDER BY payment_id;


-- Q4. INVOICE IDs REFERENCED BY MULTIPLE PAYMENTS
-- This is a review list, NOT an error declaration.
SELECT * FROM v_payment_invoice_reference_frequency
WHERE payment_reference_count > 1
ORDER BY payment_reference_count DESC, invoice_id;


-- Q5. BILL IDs REFERENCED BY MULTIPLE PAYMENTS
-- This is a review list, NOT an error declaration.
SELECT * FROM v_payment_bill_reference_frequency
WHERE payment_reference_count > 1
ORDER BY payment_reference_count DESC, bill_id;


-- Q6. PAYMENT REFERENCE STRUCTURAL QA
SELECT COUNT(*) AS total_payment_rows,
COUNT(DISTINCT payment_id) AS distinct_payment_ids,
COUNT(*) - COUNT(DISTINCT payment_id) AS duplicate_payment_id_count,
SUM(payment_id IS NULL) AS missing_payment_id_count
FROM v_payment_reference_integrity;


-- Q7. ALLOCATION REVIEW STATUS SUMMARY
SELECT allocation_review_status, COUNT(*) AS payment_count
FROM v_payment_reference_integrity
GROUP BY allocation_review_status
ORDER BY payment_count DESC;


-- Q8. FINAL PHASE 7.4 CERTIFICATION SUMMARY
SELECT COUNT(*) AS total_payment_rows,
SUM(linkage_class = 'BOTH REFERENCES') AS dual_reference_payments,
SUM(linkage_class = 'INVOICE ONLY') AS invoice_only_payments,
SUM(linkage_class = 'BILL ONLY') AS bill_only_payments,
SUM(linkage_class = 'NEITHER REFERENCE') AS unlinked_payments,
SUM(reference_integrity_class = 'INVOICE REFERENCE NOT FOUND') AS invoice_reference_not_found,
SUM(reference_integrity_class = 'BILL REFERENCE NOT FOUND') AS bill_reference_not_found,
SUM(reference_integrity_class = 'BOTH REFERENCED IDS NOT FOUND') AS both_references_not_found,
SUM(reference_integrity_class = 'BOTH REFERENCES EXIST - ALLOCATION AMBIGUOUS') AS dual_existing_ambiguous
FROM v_payment_reference_integrity;


-- STEP 6: VIEW EXISTENCE CHECK
SELECT TABLE_NAME, TABLE_TYPE
FROM information_schema.tables
WHERE table_schema = 'cashflow_iq' AND TABLE_NAME IN ('v_payment_reference_integrity',
'v_payment_invoice_reference_frequency','v_payment_bill_reference_frequency',
'v_payment_reference_exceptions') ORDER BY TABLE_NAME;



---------------------------------------------------------------------------------------------------
----------------------- PHASE 7.5 FINAL FINANCIAL EVIDENCE CERTIFICATION --------------------------
-- Purpose:
-- 1. Freeze evidence decisions.
-- 2. Record source-level permitted/restricted usage.
-- 3. Record KPI eligibility.
--
-- READ ONLY:
-- No source table modifications.
-- No payment allocation.
-- No bank matching.
-- No currency aggregation.

-- STEP 1: SOURCE EVIDENCE CERTIFICATION REGISTER
CREATE OR REPLACE VIEW
v_phase_7_5_evidence_register AS
SELECT 'AR INVOICE RECONCILIATION' AS evidence_area,30965 AS baseline_record_count,
6621 AS qualified_record_count,'LIMITED / QUALIFIED SUBSET ONLY' AS certification_status,
'Use qualified records for supported AR date analysis after Power BI aging logic is corrected' AS permitted_use,
'Do not use unqualified records for date-dependent aging or DSO calculations' AS restricted_use
UNION ALL
SELECT 'AP SUPPLEMENTARY',800, 800,'CERTIFIED FOR INVOICE STATUS REPORTING',
'Invoice counts, status distribution and gross invoice face value',
'Do not treat partial invoice gross value as actual outstanding liability'
UNION ALL
SELECT 'SALES INVOICES',250,250,'ACCRUAL EVIDENCE ONLY',
'Invoice issuance and sales accrual analysis','Not proof of customer cash receipts'
UNION ALL
SELECT 'VENDOR BILLS',200,200,'ACCRUAL EVIDENCE ONLY','Vendor bill and AP accrual analysis',
'Not proof of supplier cash payments'
UNION ALL
SELECT 'PAYMENT LEDGER',300,0,'NOT CERTIFIED AS SETTLEMENT EVIDENCE',
'Reference integrity and allocation ambiguity analysis only',
'Do not report as verified cash receipts or payments'
UNION ALL
SELECT 'BANK STATEMENTS',150,0,'NOT CERTIFIED FOR CASH MOVEMENT',
'Structural and exception analysis only',
'Do not calculate cash inflows, outflows or operating cash flow'
UNION ALL
SELECT 'FINANCIAL ADJUSTMENTS',100,0,'CASH NATURE NOT ESTABLISHED',
'Adjustment reason and record-quality analysis',
'Do not classify as operating, investing or financing cash flow';


-- STEP 2: KPI ELIGIBILITY REGISTER
CREATE OR REPLACE VIEW
v_phase_7_5_kpi_eligibility AS
SELECT 'AP INVOICE COUNT' AS metric_name,'ALLOWED' AS eligibility_status,
'AP invoice population and status classification validated' AS decision_reason,
'Use 800 invoice records' AS permitted_scope
UNION ALL
SELECT 'AP PAID / OPEN / PARTIAL STATUS', 'ALLOWED', 'AP status classification validated',
'Use invoice counts and status distribution'
UNION ALL
SELECT 'AP GROSS INVOICE VALUE', 'ALLOWED','Invoice face value is available',
'Report as gross invoiced value, not outstanding liability'
UNION ALL
SELECT 'SALES INVOICE VALUE', 'ALLOWED - ACCRUAL ONLY',
'Sales invoice records are valid accrual evidence', 'Do not describe as cash collected'
UNION ALL
SELECT 'VENDOR BILL VALUE', 'ALLOWED - ACCRUAL ONLY',
'Vendor bill records are valid AP accrual evidence', 'Do not describe as cash paid'
UNION ALL
SELECT 'AR AGING', 'RESTRICTED',
'Only qualified AR records can support date-dependent analysis; Power BI aging logic requires correction',
'Qualified subset only after model validation'
UNION ALL
SELECT 'AP OUTSTANDING LIABILITY','RESTRICTED','Partial invoice gross value is not confirmed remaining balance',
'Do not calculate partial outstanding balances from gross invoice value'
UNION ALL
SELECT 'DSO','BLOCKED','Requires validated AR balance and aligned revenue denominator',
'Do not publish as certified KPI'
UNION ALL
SELECT 'DPO','BLOCKED','Requires validated AP balance and aligned purchases or COGS denominator',
'Do not publish as certified KPI'
UNION ALL
SELECT 'DIO', 'BLOCKED','Validated inventory valuation and COGS basis not established',
'Do not publish as certified KPI'
UNION ALL
SELECT 'CASH CONVERSION CYCLE', 'BLOCKED', 'DSO, DPO and DIO are not all supported',
'Do not calculate using unsupported component metrics'
UNION ALL
SELECT 'OPERATING CASH FLOW', 'BLOCKED','Bank transaction movements are not certified',
'Do not derive from raw bank amounts or balance deltas'
UNION ALL
SELECT 'CASH RECEIPTS', 'BLOCKED','Payment references do not establish settlement',
'Do not treat payment ledger amounts as verified receipts'
UNION ALL
SELECT 'CASH PAYMENTS','BLOCKED', 'Payment references and bank movements do not establish settlement',
'Do not treat payment ledger amounts as verified supplier payments';


-- STEP 3: SOURCE CERTIFICATION OUTPUT
SELECT * FROM v_phase_7_5_evidence_register
ORDER BY evidence_area;


-- STEP 4: KPI ELIGIBILITY OUTPUT
SELECT * FROM v_phase_7_5_kpi_eligibility
ORDER BY CASE eligibility_status
WHEN 'ALLOWED' THEN 1
WHEN 'ALLOWED - ACCRUAL ONLY' THEN 2
WHEN 'RESTRICTED' THEN 3
ELSE 4 END, metric_name;


-- STEP 5: PAYMENT CERTIFICATION CROSS-CHECK
SELECT COUNT(*) AS payment_records,
SUM(reference_integrity_class ='BOTH REFERENCES EXIST - ALLOCATION AMBIGUOUS')
AS dual_reference_ambiguous,
SUM(reference_integrity_class ='INVOICE REFERENCE EXISTS')
AS invoice_only_existing,
SUM(reference_integrity_class ='BILL REFERENCE EXISTS')
AS bill_only_existing,
SUM(reference_integrity_class ='NO REFERENCE PROVIDED')
AS no_reference,
SUM(reference_integrity_class IN ('INVOICE REFERENCE NOT FOUND',
'BILL REFERENCE NOT FOUND','BOTH REFERENCED IDS NOT FOUND')) AS orphan_reference_count
FROM v_payment_reference_integrity;


-- STEP 6: BANK CERTIFICATION CROSS-CHECK
SELECT 'BANK MOVEMENT' AS evidence_area,'NOT CERTIFIED' AS certification_status,
'Zero certified external movements in Phase 7.2'AS certification_decision;


-- STEP 7: FINAL VIEW EXISTENCE CHECK
SELECT TABLE_NAME, TABLE_TYPE
FROM information_schema.TABLES
WHERE TABLE_SCHEMA = 'cashflow_iq'
AND TABLE_NAME IN ( 'v_phase_7_5_evidence_register', 'v_phase_7_5_kpi_eligibility',
'v_payment_reference_integrity') ORDER BY TABLE_NAME
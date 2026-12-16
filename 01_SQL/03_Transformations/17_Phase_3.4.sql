-------------- PHASE 3.4 — FINAL KPI SOURCE ELIGIBILITY & DASHBOARD READINESS. ---------------
-- Q82 — Build the KPI source inventory:
DROP TEMPORARY TABLE IF EXISTS tmp_kpi_source_inventory;

CREATE TEMPORARY TABLE tmp_kpi_source_inventory AS
SELECT c.table_schema, c.table_name, t.table_type, c.ordinal_position,
c.column_name, c.data_type, c.column_type, c.is_nullable, c.column_key
FROM information_schema.columns c
LEFT JOIN information_schema.tables t ON c.table_schema = t.table_schema
AND c.table_name = t.table_name
WHERE c.table_schema = DATABASE()
AND c.table_name IN ('customers','invoices','payments','payment_applications',
'collection_activity','disputes','dim_date','fli_accounts','fli_bank_statements',
'fli_financial_adjustments','fli_payments','fli_sales_invoices','fli_vendor_bills',
'Dataset_sheet1','v_ar_invoice_clean');
SELECT table_name, table_type,
COUNT(*) AS column_count
FROM tmp_kpi_source_inventory
GROUP BY table_name, table_type
ORDER BY table_name;


-- Q83 — Inspect every available source column:
SELECT table_name, ordinal_position, column_name, 
data_type, column_type, is_nullable, column_key
FROM tmp_kpi_source_inventory
ORDER BY table_name, ordinal_position;


-- Q84 — Identify potential KPI fields:
SELECT table_name, column_name, data_type,
CASE
WHEN LOWER(column_name) REGEXP 'invoice_date|issue_date|bill_date|document_date'
THEN 'DOCUMENT_DATE'
WHEN LOWER(column_name) REGEXP 'due_date|payment_due_date'
THEN 'DUE_DATE'
WHEN LOWER(column_name) REGEXP 'paid_date|payment_date|applied_date|settlement_date'
THEN 'PAYMENT_DATE'
WHEN LOWER(column_name) REGEXP 'invoice_amount|total_amount|amount_due|subtotal|gross_amount'
THEN 'DOCUMENT_AMOUNT'
WHEN LOWER(column_name) REGEXP 'amount_applied|applied_amount|allocated_amount'
THEN 'PAYMENT_APPLICATION_AMOUNT'
WHEN LOWER(column_name) REGEXP 'amount|transaction_amount|balance|balance_after_transaction'
THEN 'FINANCIAL_AMOUNT_OR_BALANCE'
WHEN LOWER(column_name) REGEXP 'payment_status|status'
THEN 'STATUS'
WHEN LOWER(column_name) REGEXP 'inventory|stock|cogs|cost_of_goods|cost_of_sales'
THEN 'INVENTORY_OR_COGS'
WHEN LOWER(column_name) REGEXP 'adjustment|adjustment_type|transaction_type'
THEN 'ADJUSTMENT_OR_TRANSACTION_TYPE'
WHEN LOWER(column_name) REGEXP 'currency|currency_code'
THEN 'CURRENCY'
WHEN LOWER(column_name) REGEXP 'customer_id|vendor_id|supplier_id|account_id'
THEN 'ENTITY_OR_ACCOUNT_KEY'
WHEN LOWER(column_name) REGEXP 'invoice_id|bill_id|payment_id|application_id'
THEN 'DOCUMENT_OR_PAYMENT_KEY'
ELSE 'OTHER' END AS candidate_role
FROM tmp_kpi_source_inventory
ORDER BY table_name, candidate_role, column_name;


-- Q85 — Build the KPI source eligibility matrix:
SELECT k.kpi_name, k.required_source, k.required_field_role,
COUNT(i.column_name) AS matching_fields,
GROUP_CONCAT(
CONCAT(i.table_name, '.', i.column_name)
ORDER BY i.table_name, i.column_name
SEPARATOR ' | ') AS available_source_fields,
CASE
WHEN COUNT(i.column_name) = 0 THEN 'SOURCE FIELD NOT IDENTIFIED'
ELSE 'SOURCE FIELD IDENTIFIED - VALIDATION REQUIRED'
END AS preliminary_eligibility
FROM (SELECT 'DSO' AS kpi_name,
'VISTA_AR invoices / payment_applications' AS required_source,
'DOCUMENT_DATE_OR_AMOUNT' AS required_field_role
UNION ALL
SELECT 'DSO', 'VISTA_AR payment_applications', 'PAYMENT_APPLICATION_AMOUNT'
UNION ALL
SELECT 'DPO', 'AP Dataset_sheet1 / fli_vendor_bills', 'DUE_DATE_OR_DOCUMENT_AMOUNT'
UNION ALL
SELECT 'DPO', 'AP Dataset_sheet1 / fli_vendor_bills', 'PAYMENT_DATE'
UNION ALL
SELECT 'DIO', 'Inventory and cost-of-goods data', 'INVENTORY_OR_COGS'
UNION ALL
SELECT 'CCC', 'AR, AP and inventory sources', 'DOCUMENT_DATE_OR_AMOUNT'
UNION ALL
SELECT 'OVERDUE RECEIVABLES', 'VISTA_AR invoices', 'DUE_DATE_OR_DOCUMENT_AMOUNT'
UNION ALL
SELECT 'OPERATING CASH FLOW', 'Financial Ledger bank statements',
'FINANCIAL_AMOUNT_OR_BALANCE'
UNION ALL
SELECT 'OPERATING CASH FLOW', 'Financial Ledger adjustments',
'ADJUSTMENT_OR_TRANSACTION_TYPE') k
LEFT JOIN tmp_kpi_source_inventory i ON ((k.required_field_role = 'DOCUMENT_DATE_OR_AMOUNT'
AND LOWER(i.column_name) REGEXP 'invoice_date|issue_date|total_amount|invoice_amount|amount_due')
OR (k.required_field_role = 'PAYMENT_APPLICATION_AMOUNT'
AND LOWER(i.column_name) REGEXP 'amount_applied|applied_amount|allocated_amount')
OR (k.required_field_role = 'DUE_DATE_OR_DOCUMENT_AMOUNT'
AND LOWER(i.column_name) REGEXP 'due_date|amount_due|total_amount|invoice_amount')
OR(k.required_field_role = 'PAYMENT_DATE'
AND LOWER(i.column_name) REGEXP 'paid_date|payment_date|settlement_date')
OR (k.required_field_role = 'INVENTORY_OR_COGS'
AND LOWER(i.column_name) REGEXP 'inventory|stock|cogs|cost_of_goods|cost_of_sales')
OR (k.required_field_role = 'FINANCIAL_AMOUNT_OR_BALANCE'
AND LOWER(i.column_name) REGEXP 'transaction_amount|balance_after_transaction'
)OR (k.required_field_role = 'ADJUSTMENT_OR_TRANSACTION_TYPE'
AND LOWER(i.column_name) REGEXP 'adjustment|adjustment_type|transaction_type'))
GROUP BY k.kpi_name, k.required_source, k.required_field_role
ORDER BY FIELD(k.kpi_name, 'DSO', 'DPO', 'DIO', 'CCC',
'OVERDUE RECEIVABLES', 'OPERATING CASH FLOW'), k.required_field_role;


-- Q86 — Final validation evidence and known exclusions:
SELECT 'PAYMENT REGISTER' AS control_area, '300 records / $517,434.78' AS observed_result,
'Population complete; arithmetic control passed' AS assessment
UNION ALL
SELECT 'AR PAYMENT CANDIDATES', '30 records / $50,108.25',
'No bank corroboration; exclude from confirmed settlement KPIs'
UNION ALL
SELECT 'AP PAYMENT CANDIDATES', '35 records / $67,138.22',
'No bank corroboration; exclude from confirmed settlement KPIs'
UNION ALL
SELECT 'DUAL-LINKED PAYMENTS', '234 records / $399,412.51',
'Quarantine; exclude from AR/AP reconciliation'
UNION ALL
SELECT 'UNASSIGNED PAYMENT', '1 record / $775.80',
'Exclude from document-level reconciliation'
UNION ALL
SELECT 'BANK CORROBORATION', '0 of 65 candidates matched; 150 bank transactions',
'No payment-bank corroboration under tested rules'
UNION ALL
SELECT 'BANK SIGN VALIDATION', 'Previously identified sign inconsistencies', 
'Do not infer cash-flow direction from transaction sign alone';



----------------- PHASE 3.4A — AR/AP KPI feasibility and balance validation ----------------
-- Q87 — Validate the AR invoice population:
SELECT COUNT(*) AS invoice_rows,
COUNT(DISTINCT invoice_id) AS distinct_invoice_ids,
SUM(invoice_id IS NULL) AS missing_invoice_ids,
SUM(customer_id IS NULL) AS missing_customer_ids,
SUM(invoice_date IS NULL) AS missing_invoice_dates,
SUM(due_date IS NULL) AS missing_due_dates,
SUM(invoice_date IS NOT NULL
AND due_date IS NOT NULL
AND due_date < invoice_date) AS invalid_date_sequences,
SUM(invoice_amount IS NULL) AS missing_invoice_amounts,
SUM(invoice_amount <= 0) AS nonpositive_invoice_amounts,
ROUND(SUM(invoice_amount), 2) AS total_invoice_amount,
ROUND(AVG(invoice_amount), 2) AS average_invoice_amount,
MIN(invoice_date) AS earliest_invoice_date,
MAX(invoice_date) AS latest_invoice_date
FROM invoices;

#Check currency distribution separately:
SELECT currency, COUNT(*) AS invoice_count,
ROUND(SUM(invoice_amount), 2) AS invoice_amount
FROM invoices
GROUP BY currency
ORDER BY currency;


-- Q88 — Validate payment application integrity:
-- Q88A: Application-level integrity:
SELECT COUNT(*) AS application_rows,
COUNT(DISTINCT application_id) AS distinct_application_ids,
SUM(payment_id IS NULL) AS missing_payment_ids,
SUM(invoice_id IS NULL) AS missing_invoice_ids,
SUM(applied_amount IS NULL) AS missing_applied_amounts,
SUM(applied_amount <= 0) AS nonpositive_applied_amounts,
SUM(applied_date IS NULL) AS missing_applied_dates,
ROUND(SUM(applied_amount), 2) AS total_applied_amount,
SUM(i.invoice_id IS NULL) AS orphan_invoice_applications,
SUM(p.payment_id IS NULL) AS orphan_payment_applications
FROM payment_applications pa
LEFT JOIN invoices i ON pa.invoice_id = i.invoice_id
LEFT JOIN payments p ON pa.payment_id = p.payment_id;
    
    
-- Q88B: Payment-level application reconciliation
WITH application_totals AS (SELECT
payment_id, COUNT(*) AS application_count,
SUM(applied_amount) AS total_applied
FROM payment_applications
WHERE payment_id IS NOT NULL
GROUP BY payment_id)
SELECT COUNT(*) AS payment_rows,
SUM(p.payment_amount IS NULL) AS missing_payment_amounts,
SUM(a.payment_id IS NULL) AS payments_without_applications,
SUM(a.payment_id IS NOT NULL AND a.total_applied > p.payment_amount + 0.01) 
AS overallocated_payments,
SUM(a.payment_id IS NOT NULL AND a.total_applied < p.payment_amount - 0.01) 
AS underallocated_payments,
ROUND(SUM(p.payment_amount), 2) AS total_payment_amount,
ROUND(SUM(COALESCE(a.total_applied, 0)), 2) AS total_applied_amount,
ROUND(SUM(COALESCE(p.unapplied_amount, 0)), 2) AS reported_unapplied_amount,
ROUND(SUM(p.payment_amount - COALESCE(a.total_applied, 0) - COALESCE(p.unapplied_amount, 0)
), 2) AS application_balance_difference
FROM payments p
LEFT JOIN application_totals a ON p.payment_id = a.payment_id;
    
    
    
-- Q89 — Build invoice-level outstanding AR assessment:    
DROP TEMPORARY TABLE IF EXISTS tmp_ar_invoice_kpi_assessment;

CREATE TEMPORARY TABLE tmp_ar_invoice_kpi_assessment AS
WITH application_totals AS (SELECT 
invoice_id, COUNT(*) AS application_count,
SUM(applied_amount) AS total_applied_amount,
MAX(applied_date) AS latest_application_date
FROM payment_applications
WHERE invoice_id IS NOT NULL
GROUP BY invoice_id)
SELECT i.invoice_id, i.customer_id, i.invoice_date, i.due_date, i.invoice_amount, i.currency,
COALESCE(a.application_count, 0) AS application_count,
COALESCE(a.total_applied_amount, 0) AS total_applied_amount,
a.latest_application_date,
ROUND(i.invoice_amount - COALESCE(a.total_applied_amount, 0),2) AS calculated_open_balance,
CASE
WHEN i.invoice_amount IS NULL THEN 'MISSING_INVOICE_AMOUNT'
WHEN i.invoice_amount <= 0 THEN 'NONPOSITIVE_INVOICE_AMOUNT'
WHEN i.invoice_date IS NULL OR i.due_date IS NULL THEN 'MISSING_INVOICE_DATE'
WHEN i.due_date < i.invoice_date THEN 'INVALID_DATE_SEQUENCE'
WHEN i.currency IS NULL THEN 'MISSING_CURRENCY'
WHEN COALESCE(a.total_applied_amount, 0) < 0 THEN 'NEGATIVE_APPLICATION_TOTAL'
WHEN COALESCE(a.total_applied_amount, 0)> i.invoice_amount + 0.01 THEN 'OVERAPPLIED_INVOICE'
ELSE 'AR_BALANCE_CANDIDATE'
END AS eligibility_status
FROM invoices i
LEFT JOIN application_totals a ON i.invoice_id = a.invoice_id;
    
    
    
# Now summarize:   
-- Q89A: Eligibility breakdown
SELECT eligibility_status, COUNT(*) AS invoice_count,
ROUND(SUM(invoice_amount), 2) AS invoice_amount,
ROUND(SUM(total_applied_amount), 2) AS applied_amount,
ROUND(SUM(calculated_open_balance), 2) AS calculated_open_balance
FROM tmp_ar_invoice_kpi_assessment
GROUP BY eligibility_status
ORDER BY invoice_count DESC;    
    
    
    
-- Q89B: Outstanding AR aging candidates
SELECT currency, COUNT(*) AS invoice_count,
SUM(calculated_open_balance > 0.01) AS open_invoice_count,
ROUND(SUM(CASE WHEN calculated_open_balance > 0.01
THEN calculated_open_balance
ELSE 0 END), 2) AS positive_open_ar,
ROUND(SUM(CASE WHEN calculated_open_balance > 0.01
AND due_date < CURRENT_DATE() THEN calculated_open_balance
ELSE 0 END), 2) AS overdue_ar,
ROUND(SUM(CASE WHEN calculated_open_balance > 0.01 
AND due_date >= CURRENT_DATE() THEN calculated_open_balance
ELSE 0 END), 2) AS not_yet_due_ar
FROM tmp_ar_invoice_kpi_assessment
WHERE eligibility_status = 'AR_BALANCE_CANDIDATE'
GROUP BY currency;


-- Q90 — Validate AP vendor-bill source feasibility:   
-- Q90A: AP vendor-bill quality
SELECT COUNT(*) AS vendor_bill_rows,
COUNT(DISTINCT bill_id) AS distinct_bill_ids,
SUM(account_id IS NULL) AS missing_account_ids,
SUM(amount_due IS NULL) AS missing_amounts,
SUM(amount_due <= 0) AS nonpositive_amounts,
SUM(due_date IS NULL) AS missing_due_dates,
ROUND(SUM(amount_due), 2) AS total_bill_amount,
MIN(due_date) AS earliest_due_date,
MAX(due_date) AS latest_due_date
FROM fli_vendor_bills;    
    
    
-- Q90B: AP status distribution
SELECT payment_status, COUNT(*) AS bill_count,
ROUND(SUM(amount_due), 2) AS bill_amount
FROM fli_vendor_bills
GROUP BY payment_status
ORDER BY bill_count DESC;    


-- Q90C: Identify available AP supplementary tables
SELECT table_name, table_type
FROM information_schema.tables
WHERE table_schema = DATABASE()
AND (LOWER(table_name) LIKE '%ap%' OR LOWER(table_name) LIKE '%vendor%'
OR LOWER(table_name) LIKE '%bill%' OR LOWER(table_name) LIKE '%purchase%'
OR LOWER(table_name) LIKE '%dataset%')
ORDER BY table_name;


-- Q91 — Validate bank transaction classification for cash-flow analysis:
-- Q91A: Bank transaction type and sign profile
SELECT transaction_type, COUNT(*) AS transaction_count,
SUM(transaction_amount IS NULL) AS missing_amounts,
SUM(transaction_amount < 0) AS negative_amounts,
SUM(transaction_amount > 0) AS positive_amounts,
ROUND(SUM(transaction_amount), 2) AS signed_amount_total,
ROUND(SUM(ABS(transaction_amount)), 2) AS absolute_amount_total
FROM fli_bank_statements
GROUP BY transaction_type
ORDER BY transaction_count DESC;


-- Q91B: Account classification
SELECT a.account_type, a.currency,
COUNT(DISTINCT a.account_id) AS account_count,
COUNT(b.transaction_id) AS transaction_count,
ROUND(SUM(b.transaction_amount), 2) AS signed_transaction_total
FROM fli_accounts a
LEFT JOIN fli_bank_statements b ON a.account_id = b.account_id
GROUP BY a.account_type, a.currency
ORDER BY a.account_type, a.currency;


-- Q91C: Financial adjustment classification
SELECT adjustment_reason, COUNT(*) AS adjustment_count,
SUM(adjustment_amount IS NULL) AS missing_amounts,
SUM(adjustment_amount < 0) AS negative_adjustments,
SUM(adjustment_amount > 0) AS positive_adjustments,
ROUND(SUM(adjustment_amount), 2) AS adjustment_total
FROM fli_financial_adjustments
GROUP BY adjustment_reason
ORDER BY adjustment_count DESC;


-- Q92 — Produce the final KPI readiness scorecard:
SELECT 'DSO' AS kpi_name,'CONDITIONAL' AS current_status,
'Invoice and payment application data require reconciliation' AS decision_reason
UNION ALL
SELECT 'OVERDUE RECEIVABLES','CONDITIONAL',
'Invoice balances must pass application validation'
UNION ALL
SELECT 'DPO','NOT READY','Bill date and independently validated payment evidence required'
UNION ALL
SELECT 'DIO','UNAVAILABLE','No inventory or COGS source identified'
UNION ALL
SELECT 'CCC','UNAVAILABLE','DIO unavailable and DPO not ready'
UNION ALL
SELECT 'OPERATING CASH FLOW','NOT READY',
'Bank sign and operating transaction classification unresolved';
    



-------------- PHASE 3.4B - AR APPLICATION VALIDATION, AP SOURCE DISCOVERY, ----------------
-------------------------- BANK BALANCE MOVEMENT VALIDATION --------------------------------

-- Q93A — FIXED: APPLICATION-LEVEL INTEGRITY
SELECT COUNT(*) AS application_rows,
COUNT(DISTINCT pa.application_id) AS distinct_application_ids,
SUM(pa.application_id IS NULL) AS missing_application_ids,
SUM(pa.payment_id IS NULL) AS missing_payment_ids,
SUM(pa.invoice_id IS NULL) AS missing_invoice_ids,
SUM(pa.applied_amount IS NULL) AS missing_applied_amounts,
SUM(pa.applied_amount <= 0) AS nonpositive_applications,
SUM(pa.applied_date IS NULL) AS missing_applied_dates,
SUM(p.payment_id IS NULL) AS orphan_payment_applications,
SUM(i.invoice_id IS NULL) AS orphan_invoice_applications,
SUM(pa.applied_amount) AS total_applied_amount
FROM payment_applications pa
LEFT JOIN payments p ON pa.payment_id = p.payment_id
LEFT JOIN invoices i ON pa.invoice_id = i.invoice_id;



-- Q93B — CUSTOMER CONSISTENCY
# Application payment customer must match invoice customer.
SELECT COUNT(*) AS joined_application_rows,
SUM(p.customer_id IS NULL) AS missing_payment_customer,
SUM(i.customer_id IS NULL) AS missing_invoice_customer,
SUM(p.customer_id IS NOT NULL AND i.customer_id IS NOT NULL
AND p.customer_id <> i.customer_id) AS customer_mismatch_rows,
COUNT(DISTINCT CASE
WHEN p.customer_id <> i.customer_id THEN pa.application_id
END) AS distinct_mismatched_applications
FROM payment_applications pa
JOIN payments p ON pa.payment_id = p.payment_id
JOIN invoices i ON pa.invoice_id = i.invoice_id;


-- Q93C — APPLICATION DATE SEQUENCE VALIDATION
SELECT COUNT(*) AS joined_application_rows,
SUM(p.payment_date IS NULL) AS missing_payment_dates,
SUM(pa.applied_date IS NULL) AS missing_application_dates,
SUM(p.payment_date IS NOT NULL AND pa.applied_date IS NOT NULL
AND pa.applied_date < p.payment_date) AS application_before_payment,
SUM(p.payment_date IS NOT NULL AND pa.applied_date IS NOT NULL
AND pa.applied_date > CURRENT_DATE()) AS future_application_dates,
SUM(p.payment_date IS NOT NULL AND pa.applied_date IS NOT NULL
AND p.payment_date > CURRENT_DATE()) AS future_payment_dates
FROM payment_applications pa
JOIN payments p ON pa.payment_id = p.payment_id;


-- Q93D — APPLICATION QUALITY CLASSIFICATION
SELECT CASE
WHEN p.payment_id IS NULL THEN 'ORPHAN_PAYMENT'
WHEN i.invoice_id IS NULL THEN 'ORPHAN_INVOICE'
WHEN pa.applied_amount IS NULL THEN 'MISSING_AMOUNT'
WHEN pa.applied_amount <= 0 THEN 'NONPOSITIVE_AMOUNT'
WHEN p.customer_id IS NULL OR i.customer_id IS NULL THEN 'MISSING_CUSTOMER'
WHEN p.customer_id <> i.customer_id THEN 'CUSTOMER_MISMATCH'
WHEN p.payment_date IS NULL OR pa.applied_date IS NULL THEN 'MISSING_APPLICATION_DATE'
WHEN pa.applied_date < p.payment_date THEN 'APPLICATION_BEFORE_PAYMENT'
ELSE 'STRUCTURALLY_VALID_CANDIDATE' END AS application_quality_status,
COUNT(*) AS application_rows,
SUM(pa.applied_amount) AS applied_amount
FROM payment_applications pa
LEFT JOIN payments p ON pa.payment_id = p.payment_id
LEFT JOIN invoices i ON pa.invoice_id = i.invoice_id
GROUP BY application_quality_status
ORDER BY application_rows DESC;


-- Q94A — FUTURE-DATED AR INVOICE CHECK
SELECT COUNT(*) AS invoice_rows,
SUM(invoice_date > CURRENT_DATE()) AS future_invoice_dates,
SUM(due_date > CURRENT_DATE()) AS future_due_dates,
MIN(invoice_date) AS earliest_invoice_date,
MAX(invoice_date) AS latest_invoice_date,
MIN(due_date) AS earliest_due_date,
MAX(due_date) AS latest_due_date
FROM invoices;


-- Q94B — FUTURE-DATED INVOICE DETAILS
SELECT invoice_id, customer_id, invoice_date, due_date, invoice_amount, currency,
DATEDIFF(invoice_date, CURRENT_DATE()) AS days_after_today
FROM invoices
WHERE invoice_date > CURRENT_DATE()
ORDER BY invoice_date, invoice_id;



-- Q94C — REBUILD AR BALANCES USING ONLY STRUCTURALLY VALID APPLICATION CANDIDATES
# This is a diagnostic comparison, not final certification.
DROP TEMPORARY TABLE IF EXISTS tmp_ar_valid_application_totals;

CREATE TEMPORARY TABLE tmp_ar_valid_application_totals AS
SELECT pa.invoice_id,
SUM(pa.applied_amount) AS structurally_valid_applied_amount
FROM payment_applications pa
JOIN payments p ON pa.payment_id = p.payment_id
JOIN invoices i ON pa.invoice_id = i.invoice_id
WHERE pa.applied_amount > 0 AND pa.applied_date IS NOT NULL
AND p.payment_date IS NOT NULL AND p.customer_id IS NOT NULL
AND i.customer_id IS NOT NULL AND p.customer_id = i.customer_id
AND pa.applied_date >= p.payment_date
GROUP BY pa.invoice_id;

SELECT COUNT(*) AS invoice_rows,
SUM(i.invoice_amount) AS invoice_amount,
SUM(COALESCE(v.structurally_valid_applied_amount, 0)) AS structurally_valid_applied_amount,
SUM(i.invoice_amount - COALESCE(v.structurally_valid_applied_amount, 0)
) AS calculated_open_balance,
SUM(GREATEST(i.invoice_amount - COALESCE(v.structurally_valid_applied_amount, 0),0)
) AS positive_open_balance,
SUM(CASE WHEN i.due_date < CURRENT_DATE()
THEN GREATEST(i.invoice_amount - COALESCE(v.structurally_valid_applied_amount, 0),0)
ELSE 0 END) AS overdue_positive_open_balance
FROM invoices i
LEFT JOIN tmp_ar_valid_application_totals v ON i.invoice_id = v.invoice_id
WHERE i.invoice_date IS NOT NULL AND i.due_date IS NOT NULL
AND i.invoice_date <= i.due_date AND i.invoice_amount > 0
AND i.currency = 'USD' AND i.invoice_date <= CURRENT_DATE();


-- Q94D — INVOICE-LEVEL OVERAPPLICATION AFTER VALIDATION
SELECT COUNT(*) AS overapplied_invoice_count,
SUM(i.invoice_amount) AS invoice_amount,
SUM(v.structurally_valid_applied_amount) AS applied_amount,
SUM(v.structurally_valid_applied_amount - i.invoice_amount) AS overapplied_amount
FROM invoices i
JOIN tmp_ar_valid_application_totals v ON i.invoice_id = v.invoice_id
WHERE v.structurally_valid_applied_amount > i.invoice_amount;


-- Q95A — AP SUPPLEMENTARY TABLE SCHEMA
SELECT TABLE_NAME, ORDINAL_POSITION, COLUMN_NAME, COLUMN_TYPE, IS_NULLABLE, COLUMN_KEY
FROM information_schema.columns
WHERE table_schema = DATABASE()
AND TABLE_NAME IN ('ap_supplementary','fli_vendor_bills','v_ap_supplementary_clean',
'v_ap_vendor_summary','v_fli_vendor_bill_clean','v_fli_monthly_bill_summary')
ORDER BY TABLE_NAME, ORDINAL_POSITION;


-- Q95B — AP SUPPLEMENTARY SOURCE ROW COUNTS
SELECT 'ap_supplementary' AS source_name, COUNT(*) AS row_count
FROM ap_supplementary
UNION ALL
SELECT 'fli_vendor_bills', COUNT(*)
FROM fli_vendor_bills
UNION ALL
SELECT 'v_ap_supplementary_clean', COUNT(*)
FROM v_ap_supplementary_clean
UNION ALL
SELECT 'v_ap_vendor_summary', COUNT(*)
FROM v_ap_vendor_summary
UNION ALL
SELECT 'v_fli_vendor_bill_clean', COUNT(*)
FROM v_fli_vendor_bill_clean
UNION ALL
SELECT 'v_fli_monthly_bill_summary', COUNT(*)
FROM v_fli_monthly_bill_summary;


-- Q95C — AP SUPPLEMENTARY SAMPLE
SELECT * FROM ap_supplementary
LIMIT 10;


-- Q95D — AP VIEW DEFINITIONS
SHOW CREATE VIEW v_ap_supplementary_clean;

SHOW CREATE VIEW v_ap_vendor_summary;

SHOW CREATE VIEW v_fli_vendor_bill_clean;

SHOW CREATE VIEW v_fli_monthly_bill_summary;


-- Q96A — BANK BALANCE MOVEMENT VALIDATION
/* Tests whether balance_after_transaction follows:
   previous balance + signed transaction amount
   OR
   previous balance - signed transaction amount.

   First transaction per account is excluded because no
   opening balance is available in this calculation.           */
WITH ordered_bank AS (SELECT transaction_id, account_id, transaction_date,
transaction_type, transaction_amount, balance_after_transaction,
LAG(balance_after_transaction) OVER (PARTITION BY account_id
ORDER BY transaction_date, transaction_id) AS previous_balance
FROM fli_bank_statements),
movement_test AS (SELECT *, 
balance_after_transaction - previous_balance - transaction_amount AS add_sign_difference,
balance_after_transaction - previous_balance + transaction_amount AS subtract_sign_difference
FROM ordered_bank
WHERE previous_balance IS NOT NULL)
SELECT COUNT(*) AS testable_transactions,
SUM(ABS(add_sign_difference) < 0.01) AS matches_previous_balance_plus_amount,
SUM(ABS(subtract_sign_difference) < 0.01) AS matches_previous_balance_minus_amount,
SUM(ABS(add_sign_difference) >= 0.01 AND ABS(subtract_sign_difference) >= 0.01
) AS matches_neither_rule,
AVG(ABS(add_sign_difference)) AS avg_add_rule_difference,
AVG(ABS(subtract_sign_difference)) AS avg_subtract_rule_difference
FROM movement_test;


-- Q96B — BANK MOVEMENT VALIDATION BY ACCOUNT
WITH ordered_bank AS (SELECT transaction_id, account_id, transaction_date,
transaction_type, transaction_amount, balance_after_transaction,
LAG(balance_after_transaction) OVER (PARTITION BY account_id
ORDER BY transaction_date, transaction_id) AS previous_balance
FROM fli_bank_statements),
movement_test AS (SELECT *,
balance_after_transaction - previous_balance - transaction_amount AS add_sign_difference,
balance_after_transaction - previous_balance + transaction_amount AS subtract_sign_difference
FROM ordered_bank
WHERE previous_balance IS NOT NULL)
SELECT account_id, COUNT(*) AS testable_transactions,
SUM(ABS(add_sign_difference) < 0.01) AS add_rule_matches,
SUM(ABS(subtract_sign_difference) < 0.01) AS subtract_rule_matches,
SUM(ABS(add_sign_difference) >= 0.01 AND ABS(subtract_sign_difference) >= 0.01
) AS neither_rule_matches
FROM movement_test
GROUP BY account_id
ORDER BY account_id;


-- Q97 — BANK TRANSACTION SIGN PROFILE BY ACCOUNT TYPE
SELECT a.account_type, a.currency, b.transaction_type, COUNT(*) AS transaction_count,
SUM(b.transaction_amount < 0) AS negative_amounts,
SUM(b.transaction_amount > 0) AS positive_amounts,
SUM(b.transaction_amount = 0) AS zero_amounts,
SUM(b.transaction_amount) AS signed_amount_total,
SUM(ABS(b.transaction_amount)) AS absolute_amount_total
FROM fli_bank_statements b
JOIN fli_accounts a ON b.account_id = a.account_id
GROUP BY a.account_type, a.currency, b.transaction_type
ORDER BY a.account_type, a.currency, b.transaction_type;


-- Q98A — FINANCIAL ADJUSTMENT POPULATION AND SIGN SUMMARY
SELECT COUNT(*) AS adjustment_rows,
COUNT(DISTINCT adjustment_id) AS distinct_adjustment_ids,
SUM(adjustment_id IS NULL) AS missing_adjustment_ids,
SUM(account_id IS NULL) AS missing_account_ids,
SUM(adjustment_amount IS NULL) AS missing_adjustment_amounts,
SUM(adjustment_date IS NULL) AS missing_adjustment_dates,
SUM(adjustment_amount < 0) AS negative_adjustments,
SUM(adjustment_amount > 0) AS positive_adjustments,
SUM(adjustment_amount = 0) AS zero_adjustments,
SUM(adjustment_amount) AS net_adjustment_amount,
SUM(ABS(adjustment_amount)) AS gross_adjustment_amount,
MIN(adjustment_date) AS earliest_adjustment_date,
MAX(adjustment_date) AS latest_adjustment_date
FROM fli_financial_adjustments;


-- Q98B — ADJUSTMENTS BY ACCOUNT TYPE AND CURRENCY 
SELECT a.account_type, a.currency,
COUNT(*) AS adjustment_count,
SUM(f.adjustment_amount < 0) AS negative_adjustments,
SUM(f.adjustment_amount > 0) AS positive_adjustments,
SUM(f.adjustment_amount) AS net_adjustment_amount
FROM fli_financial_adjustments f
LEFT JOIN fli_accounts a ON f.account_id = a.account_id
GROUP BY a.account_type, a.currency
ORDER BY a.account_type, a.currency;




----------------- CASHFLOW IQ | PHASE 3.4C — FINAL KPI SOURCE CERTIFICATION ----------------
-- Q99 — BUILD INVOICE-LEVEL AR RECONCILIATION VIEW
CREATE OR REPLACE VIEW v_ar_invoice_reconciliation AS
SELECT i.invoice_id, i.customer_id, i.invoice_date, i.due_date, i.currency, i.invoice_amount,
COALESCE(a.applied_amount, 0) AS applied_amount,
ROUND(i.invoice_amount - COALESCE(a.applied_amount, 0), 2) AS calculated_open_balance,
CASE
WHEN i.invoice_amount IS NULL OR i.invoice_amount <= 0 THEN 'INVALID_INVOICE_AMOUNT'
WHEN i.invoice_date IS NULL OR i.due_date IS NULL THEN 'MISSING_INVOICE_DATE'
WHEN i.invoice_date > CURRENT_DATE() THEN 'FUTURE_INVOICE'
WHEN i.due_date < i.invoice_date THEN 'INVALID_DATE_SEQUENCE'
WHEN i.currency IS NULL OR TRIM(i.currency) = '' THEN 'MISSING_CURRENCY'
WHEN COALESCE(a.applied_amount, 0) > i.invoice_amount THEN 'OVERAPPLIED_QUARANTINE'
ELSE 'QUALIFIED_BALANCE_CANDIDATE' END AS ar_quality_status
FROM invoices i
LEFT JOIN (SELECT invoice_id,
SUM(applied_amount) AS applied_amount
FROM payment_applications
GROUP BY invoice_id) a ON i.invoice_id = a.invoice_id;


-- Q100 — FINAL AR QUALITY AND BALANCE SUMMARY
SELECT ar_quality_status,
COUNT(*) AS invoice_count,
ROUND(SUM(invoice_amount), 2) AS invoice_amount,
ROUND(SUM(applied_amount), 2) AS applied_amount,
ROUND(SUM(calculated_open_balance), 2) AS calculated_open_balance
FROM v_ar_invoice_reconciliation
GROUP BY ar_quality_status
ORDER BY invoice_count DESC;


-- Q101 — QUALIFIED AR SNAPSHOT BY CURRENCY
SELECT currency, COUNT(*) AS qualified_invoice_count,
ROUND(SUM(calculated_open_balance), 2) AS positive_open_ar,
ROUND(SUM(CASE WHEN due_date < CURRENT_DATE() AND calculated_open_balance > 0
THEN calculated_open_balance ELSE 0 END), 2) AS overdue_open_ar,
SUM(CASE WHEN due_date < CURRENT_DATE() AND calculated_open_balance > 0
THEN 1 ELSE 0 END) AS overdue_invoice_count
FROM v_ar_invoice_reconciliation
WHERE ar_quality_status = 'QUALIFIED_BALANCE_CANDIDATE' AND calculated_open_balance > 0
GROUP BY currency
ORDER BY currency;


-- Q102A — AP SUPPLEMENTARY SOURCE QUALITY
SELECT currency, payment_status, payment_date_check, COUNT(*) AS record_count,
SUM(amount IS NULL) AS missing_amounts,
SUM(amount <= 0) AS nonpositive_amounts,
SUM(invoice_date IS NULL) AS missing_invoice_dates,
SUM(due_date IS NULL) AS missing_due_dates,
SUM(due_date < invoice_date) AS invalid_date_sequences,
SUM(invoice_date > CURRENT_DATE()) AS future_invoice_dates,
SUM(payment_status = 'PAID' AND paid_date IS NULL) AS paid_without_paid_date,
SUM(payment_status IN ('OPEN', 'PARTIAL') AND paid_date IS NOT NULL
) AS unpaid_with_paid_date,
ROUND(SUM(amount), 2) AS gross_invoice_amount
FROM v_ap_supplementary_clean
GROUP BY currency, payment_status, payment_date_check
ORDER BY currency, payment_status;


-- Q102B — PAID AP PAYMENT TIMING (NOT DPO)
SELECT currency, COUNT(*) AS paid_invoice_count,
ROUND(AVG(DATEDIFF(paid_date, invoice_date)), 2) AS average_days_to_payment,
ROUND(AVG(DATEDIFF(paid_date, due_date)), 2) AS average_days_vs_due_date,
SUM(paid_date > due_date) AS late_paid_invoice_count,
SUM(paid_date <= due_date) AS on_time_or_early_invoice_count,
ROUND(SUM(amount), 2) AS gross_amount_of_paid_invoices
FROM v_ap_supplementary_clean
WHERE payment_status = 'PAID' AND payment_date_check = 'CONSISTENT' 
AND amount > 0 AND invoice_date IS NOT NULL AND due_date IS NOT NULL 
AND paid_date IS NOT NULL AND due_date >= invoice_date
GROUP BY currency
ORDER BY currency;


-- Q102C — FINAL KPI SOURCE READINESS
SELECT 'Overdue AR' AS kpi, 'QUALIFIED SNAPSHOT ONLY' AS readiness,
'Use Q101; exclude all non-qualified and overapplied invoices' AS limitation
UNION ALL
SELECT 'DSO','NOT CERTIFIED','Average AR and validated credit-sales basis not established'
UNION ALL
SELECT 'AP payment timing','USABLE WITH QUALITY FILTERS','Use Q102B; report by currency'
UNION ALL
SELECT 'DPO','NOT AVAILABLE','Average AP balance and purchases/COGS basis unavailable'
UNION ALL
SELECT 'DIO / CCC','NOT AVAILABLE','Inventory and COGS source unavailable'
UNION ALL
SELECT 'Operating cash flow','NOT CERTIFIED','Bank signs and balance movements failed validation'
UNION ALL
SELECT 'Payment settlement','NOT BANK CONFIRMED','Do not use fli_payments as confirmed settlement evidence';




----------- PHASE 3.4D FINAL EXCEPTION INVESTIGATION — SCHEMA & RECORD DISCOVERY -----------
-- Q103: AP supplementary schema
SHOW CREATE TABLE ap_supplementary;

-- Q104: FLI payment schema
SHOW CREATE TABLE fli_payments;

-- Q105: FLI account schema
SHOW CREATE TABLE fli_accounts;

-- Q106: Bank statement schema
SHOW CREATE TABLE fli_bank_statements;

-- Q107: Financial adjustment schema
SHOW CREATE TABLE fli_financial_adjustments;

-- Q108: Sales invoice schema
SHOW CREATE TABLE fli_sales_invoices;

-- Q109: Vendor bill schema
SHOW CREATE TABLE fli_vendor_bills;


-- Q110: AP payment date exception profile
SELECT status, COUNT(*) AS total_records,
SUM(paid_date IS NULL) AS missing_paid_dates,
SUM(paid_date IS NOT NULL) AS populated_paid_dates,
MIN(paid_date) AS earliest_paid_date,
MAX(paid_date) AS latest_paid_date
FROM ap_supplementary
GROUP BY status
ORDER BY status;


-- Q111: Dual-linked and unassigned payment records
SELECT payment_id, invoice_id, bill_id
FROM fli_payments
WHERE invoice_id IS NOT NULL AND bill_id IS NOT NULL
OR invoice_id IS NULL AND bill_id IS NULL
ORDER BY payment_id;


-- Q112: Overall payment linkage classification
SELECT CASE
WHEN invoice_id IS NOT NULL AND bill_id IS NOT NULL THEN 'DUAL_LINKED'
WHEN invoice_id IS NOT NULL THEN 'AR_ONLY'
WHEN bill_id IS NOT NULL THEN 'AP_ONLY'
ELSE 'UNASSIGNED' END AS linkage_type,
COUNT(*) AS payment_count
FROM fli_payments
GROUP BY linkage_type
ORDER BY linkage_type;


-- Q113: Bank statement transaction classification
SELECT COUNT(*) AS total_records,
COUNT(DISTINCT account_id) AS distinct_accounts,
MIN(transaction_date) AS first_transaction_date,
MAX(transaction_date) AS last_transaction_date
FROM fli_bank_statements;


-- Q114: Financial adjustment date coverage
SELECT COUNT(*) AS total_adjustments,
COUNT(DISTINCT account_id) AS distinct_accounts,
MIN(adjustment_date) AS first_adjustment_date,
MAX(adjustment_date) AS last_adjustment_date
FROM fli_financial_adjustments;


-- Q115: Final source inventory
SELECT 'fli_payments' AS source_name, COUNT(*) AS row_count
FROM fli_payments
UNION ALL
SELECT 'fli_bank_statements', COUNT(*)
FROM fli_bank_statements
UNION ALL
SELECT 'fli_financial_adjustments', COUNT(*)
FROM fli_financial_adjustments
UNION ALL
SELECT 'ap_supplementary', COUNT(*)
FROM ap_supplementary;



--------------------------------------------------------------------------------------------
-------------------- PHASE 3.4D FINAL FINANCIAL EXCEPTION INVESTIGATION --------------------

-- Q116: DUAL-LINKED PAYMENT ACCOUNT/CURRENCY CONSISTENCY
SELECT COUNT(*) AS dual_linked_payments,
SUM(i.account_id = b.account_id) AS same_account_count,
SUM(i.account_id <> b.account_id) AS different_account_count,
SUM(ai.currency = ab.currency) AS same_currency_count,
SUM(ai.currency <> ab.currency) AS different_currency_count
FROM fli_payments p
JOIN fli_sales_invoices i ON p.invoice_id = i.invoice_id
JOIN fli_vendor_bills b ON p.bill_id = b.bill_id
LEFT JOIN fli_accounts ai ON i.account_id = ai.account_id
LEFT JOIN fli_accounts ab ON b.account_id = ab.account_id
WHERE p.invoice_id IS NOT NULL AND p.bill_id IS NOT NULL;


-- Q117: DUAL-LINKED PAYMENT DETAIL
SELECT p.payment_id, p.amount, p.payment_date, p.invoice_id,
i.account_id AS invoice_account_id, i.total_amount AS invoice_amount, i.issue_date, 
p.bill_id, b.account_id AS bill_account_id, b.amount_due AS bill_amount, 
b.due_date, ai.currency AS invoice_currency, ab.currency AS bill_currency,
CASE WHEN i.account_id = b.account_id THEN 'SAME_ACCOUNT'
ELSE 'DIFFERENT_ACCOUNT' END AS account_relationship,
CASE WHEN ai.currency = ab.currency THEN 'SAME_CURRENCY'
ELSE 'CURRENCY_MISMATCH' END AS currency_relationship
FROM fli_payments p
JOIN fli_sales_invoices i ON p.invoice_id = i.invoice_id
JOIN fli_vendor_bills b ON p.bill_id = b.bill_id
LEFT JOIN fli_accounts ai ON i.account_id = ai.account_id
LEFT JOIN fli_accounts ab ON b.account_id = ab.account_id
WHERE p.invoice_id IS NOT NULL AND p.bill_id IS NOT NULL
ORDER BY p.payment_id;


-- Q118: PAYMENT DATA QUALITY PROFILE
SELECT COUNT(*) AS total_payments,
SUM(amount IS NULL) AS missing_amounts,
SUM(amount <= 0) AS nonpositive_amounts,
SUM(payment_date IS NULL) AS missing_payment_dates,
SUM(transaction_fee IS NULL) AS missing_fees,
SUM(transaction_fee < 0) AS negative_fees,
SUM(payment_method IS NULL) AS missing_methods,
MIN(payment_date) AS earliest_payment,
MAX(payment_date) AS latest_payment,
SUM(amount) AS total_payment_amount,
SUM(transaction_fee) AS total_transaction_fees
FROM fli_payments;


-- Q119: AR CUMULATIVE PAYMENT RECONCILIATION
WITH payment_totals AS ( SELECT invoice_id,
COUNT(*) AS payment_count,
SUM(amount) AS total_applied
FROM fli_payments
WHERE invoice_id IS NOT NULL
GROUP BY invoice_id)
SELECT i.invoice_id, i.account_id, i.total_amount,
COALESCE(p.payment_count, 0) AS payment_count,
COALESCE(p.total_applied, 0) AS total_applied,
i.total_amount - COALESCE(p.total_applied, 0) AS calculated_remaining,
CASE WHEN p.invoice_id IS NULL THEN 'NO_PAYMENT'
WHEN p.total_applied > i.total_amount THEN 'OVERAPPLIED'
WHEN p.total_applied = i.total_amount THEN 'FULLY_APPLIED'
ELSE 'PARTIALLY_APPLIED' END AS reconciliation_status
FROM fli_sales_invoices i
LEFT JOIN payment_totals p ON i.invoice_id = p.invoice_id
ORDER BY i.invoice_id;


-- Q120: AP CUMULATIVE PAYMENT RECONCILIATION
WITH payment_totals AS (SELECT bill_id,
COUNT(*) AS payment_count,
SUM(amount) AS total_paid
FROM fli_payments
WHERE bill_id IS NOT NULL
GROUP BY bill_id)
SELECT b.bill_id, b.account_id, b.amount_due,
COALESCE(p.payment_count, 0) AS payment_count,
COALESCE(p.total_paid, 0) AS total_paid,
b.amount_due - COALESCE(p.total_paid, 0) AS calculated_remaining,
CASE WHEN p.bill_id IS NULL THEN 'NO_PAYMENT'
WHEN p.total_paid > b.amount_due THEN 'OVERPAID'
WHEN p.total_paid = b.amount_due THEN 'FULLY_PAID'
ELSE 'PARTIALLY_PAID' END AS reconciliation_status
FROM fli_vendor_bills b
LEFT JOIN payment_totals p ON b.bill_id = p.bill_id
ORDER BY b.bill_id;


-- Q121: DUAL-LINKED PAYMENT AMOUNT EXPOSURE
SELECT COUNT(*) AS dual_linked_count,
SUM(p.amount) AS dual_linked_amount,
SUM(CASE WHEN i.account_id = b.account_id 
THEN p.amount ELSE 0 END) AS same_account_amount,
SUM(CASE WHEN i.account_id <> b.account_id
THEN p.amount ELSE 0 END) AS different_account_amount
FROM fli_payments p
JOIN fli_sales_invoices i ON p.invoice_id = i.invoice_id
JOIN fli_vendor_bills b ON p.bill_id = b.bill_id;


-- Q122: UNASSIGNED PAYMENT INVESTIGATION
SELECT p.*,CASE
WHEN p.amount IS NULL THEN 'MISSING_AMOUNT'
WHEN p.amount <= 0 THEN 'NONPOSITIVE_AMOUNT'
WHEN p.payment_date IS NULL THEN 'MISSING_DATE'
ELSE 'UNASSIGNED_PAYMENT' END AS exception_classification
FROM fli_payments p
WHERE p.invoice_id IS NULL AND p.bill_id IS NULL;


-- Q123: ACCOUNT MASTER QUALITY AND CLASSIFICATION
SELECT account_type, currency,
COUNT(*) AS account_count,
SUM(balance IS NULL) AS missing_balances,
SUM(balance < 0) AS negative_balances,
SUM(balance = 0) AS zero_balances,
SUM(balance) AS aggregate_recorded_balance
FROM fli_accounts
GROUP BY account_type, currency
ORDER BY account_type, currency;


-- Q124: BANK STATEMENT BALANCE ROLL-FORWARD
WITH bank_sequence AS (SELECT transaction_id, account_id, transaction_date, 
transaction_type, transaction_amount, balance_after_transaction,
LAG(balance_after_transaction) OVER (PARTITION BY account_id
ORDER BY transaction_date, transaction_id) AS previous_balance
FROM fli_bank_statements)
SELECT transaction_id, account_id, transaction_date, transaction_type, 
transaction_amount, previous_balance, balance_after_transaction,
balance_after_transaction - previous_balance AS observed_balance_change,
(balance_after_transaction - previous_balance) - transaction_amount 
AS variance_if_amount_added,
(balance_after_transaction - previous_balance) + transaction_amount
AS variance_if_amount_subtracted,
CASE WHEN previous_balance IS NULL THEN 'FIRST_ACCOUNT_RECORD'
WHEN ABS((balance_after_transaction - previous_balance)- transaction_amount) < 0.01 
THEN 'AMOUNT_ADDED'
WHEN ABS((balance_after_transaction - previous_balance)+ transaction_amount) < 0.01 
THEN 'AMOUNT_SUBTRACTED'
ELSE 'UNRECONCILED_MOVEMENT' END AS balance_rollforward_check
FROM bank_sequence
ORDER BY account_id, transaction_date, transaction_id;


-- Q125: FINANCIAL ADJUSTMENT SIGN AND REASON ANALYSIS
SELECT adjustment_reason, COUNT(*) AS adjustment_count,
SUM(adjustment_amount > 0) AS positive_count,
SUM(adjustment_amount < 0) AS negative_count,
SUM(adjustment_amount = 0) AS zero_count,
SUM(adjustment_amount IS NULL) AS missing_count,
SUM(adjustment_amount) AS net_adjustment_amount,
SUM(ABS(adjustment_amount)) AS gross_adjustment_amount
FROM fli_financial_adjustments
GROUP BY adjustment_reason
ORDER BY adjustment_count DESC;


-- Q126: AP SUPPLEMENTARY PAYMENT BEHAVIOR
SELECT currency, status,
COUNT(*) AS invoice_count,
ROUND(AVG(DATEDIFF(paid_date, invoice_date)), 2) AS avg_days_to_payment,
ROUND(AVG(DATEDIFF(paid_date, due_date)), 2) AS avg_days_vs_due,
MIN(DATEDIFF(paid_date, invoice_date)) AS minimum_days_to_payment,
MAX(DATEDIFF(paid_date, invoice_date)) AS maximum_days_to_payment,
SUM(paid_date < invoice_date) AS paid_before_invoice,
SUM(paid_date < due_date) AS paid_before_due_date,
SUM(paid_date > due_date) AS paid_after_due_date
FROM ap_supplementary
WHERE status = 'Paid'
GROUP BY currency, status
ORDER BY currency;


-- Q127: FINAL FINANCIAL SOURCE EXCEPTION COUNTS
SELECT 'FLI_PAYMENTS' AS source_name,
COUNT(*) AS total_records,
SUM(invoice_id IS NOT NULL AND bill_id IS NOT NULL) AS dual_linked,
SUM(invoice_id IS NOT NULL AND bill_id IS NULL) AS ar_only,
SUM(invoice_id IS NULL AND bill_id IS NOT NULL) AS ap_only,
SUM(invoice_id IS NULL AND bill_id IS NULL) AS unassigned
FROM fli_payments;

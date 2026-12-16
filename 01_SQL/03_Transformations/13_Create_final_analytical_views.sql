-------------------- Create final analytical views — one SQL batch ------------------------------
USE cashflow_iq;
-- =====================================================
-- 1. AR INVOICE CLEAN
-- Preserve source dates; classify quality exceptions.
-- =====================================================

CREATE OR REPLACE VIEW v_ar_invoice_clean AS
SELECT i.invoice_id, i.customer_id, c.customer_name, c.segment,
i.invoice_date, i.due_date, i.invoice_amount, c.payment_terms_days,
DATEDIFF(i.due_date, i.invoice_date) AS actual_term_days,
CASE WHEN i.invoice_date IS NULL THEN 'MISSING INVOICE DATE'
WHEN i.due_date IS NULL THEN 'MISSING DUE DATE'
WHEN c.payment_terms_days IS NULL THEN 'MISSING CUSTOMER TERMS'
WHEN i.due_date < i.invoice_date THEN 'INVALID DATE SEQUENCE'
WHEN DATEDIFF(i.due_date, i.invoice_date) > 90 THEN 'LONG PAYMENT TERM'
WHEN DATEDIFF(i.due_date, i.invoice_date)<> c.payment_terms_days THEN 'TERM MISMATCH'
ELSE 'MATCH' END AS term_check
FROM invoices i
LEFT JOIN customers c ON i.customer_id = c.customer_id;


-- =====================================================
-- 2. AR SNAPSHOT — 30 JUNE 2026
-- Only invoices and applications up to cutoff.
-- =====================================================

CREATE OR REPLACE VIEW v_ar_snapshot_20260630 AS
SELECT i.invoice_id, i.customer_id, i.customer_name,
i.segment, i.invoice_date, i.due_date, i.invoice_amount,
i.payment_terms_days, i.actual_term_days, i.term_check,
COALESCE(a.applied_amount, 0) AS applied_amount,
ROUND(i.invoice_amount - COALESCE(a.applied_amount, 0), 2) AS outstanding_balance,
COALESCE(a.application_count, 0) AS application_count,
CASE WHEN COALESCE(a.applied_amount, 0) = 0 THEN 'UNPAID'
WHEN COALESCE(a.applied_amount, 0)< i.invoice_amount - 0.01 THEN 'PARTIALLY PAID'
WHEN COALESCE(a.applied_amount, 0)<= i.invoice_amount + 0.01 THEN 'SETTLED'
ELSE 'OVERPAID' END AS payment_status,
CASE WHEN i.due_date IS NULL THEN 'MISSING DUE DATE'
WHEN i.invoice_amount - COALESCE(a.applied_amount, 0)<= 0.01 THEN 'NO OUTSTANDING'
WHEN i.due_date > '2026-06-30' THEN 'NOT DUE'
WHEN DATEDIFF('2026-06-30', i.due_date) <= 30 THEN '1-30 DAYS'
WHEN DATEDIFF('2026-06-30', i.due_date) <= 60 THEN '31-60 DAYS'
WHEN DATEDIFF('2026-06-30', i.due_date) <= 90 THEN '61-90 DAYS'
ELSE '90+ DAYS' END AS aging_bucket,
CASE WHEN i.due_date IS NULL THEN NULL
ELSE GREATEST(DATEDIFF('2026-06-30', i.due_date), 0)
END AS days_past_due
FROM v_ar_invoice_clean i
LEFT JOIN (SELECT invoice_id,
SUM(applied_amount) AS applied_amount,
COUNT(*) AS application_count
FROM payment_applications
WHERE applied_date <= '2026-06-30'
GROUP BY invoice_id
) a ON i.invoice_id = a.invoice_id
WHERE i.invoice_date <= '2026-06-30';


-- =====================================================
-- 3. CUSTOMER-LEVEL AR SUMMARY
-- One row per customer.
-- =====================================================

CREATE OR REPLACE VIEW v_ar_customer_summary AS
SELECT customer_id, customer_name, segment,
COUNT(*) AS invoice_count,
ROUND(SUM(invoice_amount), 2) AS total_invoiced,
ROUND(SUM(applied_amount), 2) AS total_applied,
ROUND(SUM(CASE WHEN outstanding_balance > 0.01
THEN outstanding_balance ELSE 0 END), 2) AS positive_outstanding,
ROUND(SUM(CASE WHEN outstanding_balance < -0.01 
THEN -outstanding_balance ELSE 0 END), 2) AS overpayment_amount,
SUM(payment_status = 'UNPAID') AS unpaid_invoices,
SUM(payment_status = 'PARTIALLY PAID') AS partially_paid_invoices,
SUM(payment_status = 'OVERPAID') AS overpaid_invoices,
SUM(aging_bucket = '90+ DAYS') AS invoices_90_plus,
ROUND(AVG(invoice_amount), 2) AS average_invoice_amount
FROM v_ar_snapshot_20260630
GROUP BY customer_id, customer_name, segment;


-- =====================================================
-- 4. AR AGING SUMMARY
-- One row per aging category.
-- =====================================================

CREATE OR REPLACE VIEW v_ar_aging_summary AS
SELECT aging_bucket, COUNT(*) AS invoice_count,
ROUND(SUM(outstanding_balance), 2)AS outstanding_amount,
ROUND(AVG(days_past_due), 2) AS average_days_past_due,
SUM(payment_status = 'UNPAID') AS unpaid_invoices,
SUM(payment_status = 'PARTIALLY PAID') AS partially_paid_invoices
FROM v_ar_snapshot_20260630
WHERE outstanding_balance > 0.01
GROUP BY aging_bucket;


-- =====================================================
-- 5. MONTHLY INVOICE SUMMARY
-- One row per invoice month.
-- =====================================================

CREATE OR REPLACE VIEW v_ar_monthly_summary AS
SELECT DATE_FORMAT(invoice_date, '%Y-%m') AS invoice_month,
COUNT(*) AS invoice_count,
COUNT(DISTINCT customer_id) AS active_customers,
ROUND(SUM(invoice_amount), 2) AS invoiced_amount,
ROUND(AVG(invoice_amount), 2) AS average_invoice_amount
FROM invoices
WHERE invoice_date IS NOT NULL
GROUP BY DATE_FORMAT(invoice_date, '%Y-%m');


-- =====================================================
-- 6. MONTHLY COLLECTION SUMMARY
-- One row per application month.
-- =====================================================

CREATE OR REPLACE VIEW v_ar_monthly_collections AS
SELECT DATE_FORMAT(applied_date, '%Y-%m') AS collection_month,
COUNT(*) AS application_count,
COUNT(DISTINCT payment_id) AS unique_payments,
COUNT(DISTINCT invoice_id) AS invoices_paid,
ROUND(SUM(applied_amount), 2) AS total_collected,
ROUND(AVG(applied_amount), 2) AS average_application_amount
FROM payment_applications
WHERE applied_date IS NOT NULL
GROUP BY DATE_FORMAT(applied_date, '%Y-%m');


-- =====================================================
-- 7. CLEAN AP SUPPLEMENTARY DATA
-- =====================================================

CREATE OR REPLACE VIEW v_ap_supplementary_clean AS
SELECT TRIM(apid) AS apid, TRIM(vendor) AS vendor,
invoice_date, due_date, amount, UPPER(TRIM(currency)) AS currency,
UPPER(TRIM(status)) AS payment_status, paid_date, TRIM(terms) AS terms,
CASE WHEN UPPER(TRIM(status)) = 'PAID'
AND paid_date IS NOT NULL THEN 'CONSISTENT'
WHEN UPPER(TRIM(status)) IN ('OPEN', 'PARTIAL')
AND paid_date IS NULL THEN 'CONSISTENT'
ELSE 'REVIEW' END AS payment_date_check
FROM ap_supplementary;


-- =====================================================
-- 8. AP VENDOR SUMMARY
-- Group by vendor AND currency to avoid mixing currencies.
-- =====================================================

CREATE OR REPLACE VIEW v_ap_vendor_summary AS
SELECT vendor, currency, COUNT(*) AS bill_count,
ROUND(SUM(amount), 2) AS total_billed,
ROUND(SUM(CASE WHEN payment_status = 'PAID'
THEN amount ELSE 0 END), 2) AS paid_amount,
ROUND(SUM(CASE WHEN payment_status IN ('OPEN', 'PARTIAL')
THEN amount ELSE 0 END), 2) AS unpaid_or_partial_amount,
SUM(payment_status = 'PAID') AS paid_bills,
SUM(payment_status = 'OPEN') AS open_bills,
SUM(payment_status = 'PARTIAL') AS partial_bills,
SUM(payment_date_check = 'REVIEW') AS records_to_review
FROM v_ap_supplementary_clean GROUP BY vendor, currency;


------------------------------------------------
-- Validate all reporting views--

-- 1. Confirm all reporting views exist
SHOW FULL TABLES
WHERE Table_type = 'VIEW';


-- 2. AR snapshot reconciliation
SELECT COUNT(*) AS invoice_count,
ROUND(SUM(invoice_amount), 2) AS invoiced,
ROUND(SUM(applied_amount), 2) AS applied,
ROUND(SUM(outstanding_balance), 2) AS net_outstanding
FROM v_ar_snapshot_20260630;


-- 3. Customer summary
SELECT COUNT(*) AS customer_count
FROM v_ar_customer_summary;


-- 4. Aging summary
SELECT * FROM v_ar_aging_summary;


-- 5. Monthly invoice trends
SELECT * FROM v_ar_monthly_summary
ORDER BY invoice_month;


-- 6. Monthly collection trends
SELECT * FROM v_ar_monthly_collections
ORDER BY collection_month;


-- 7. AP vendor summary
SELECT * FROM v_ap_vendor_summary
ORDER BY total_billed DESC
LIMIT 20;


-- 8. Data quality distribution
SELECT term_check, COUNT(*) AS invoice_count
FROM v_ar_invoice_clean
GROUP BY term_check
ORDER BY invoice_count DESC;


------------------------------------------
DESCRIBE fli_sales_invoices;
DESCRIBE fli_vendor_bills;
DESCRIBE fli_payments;
DESCRIBE fli_bank_statements;
DESCRIBE fli_accounts;
------------------------------------------
# CashFlow IQ — SQL reporting layer validated ^o^



---------------------------------------------------------------------------------------------------
-------- Creates row-level clean views, monthly summaries and an account-level summary. --------
USE cashflow_iq;
-- =========================================================
-- 1. FINANCIAL LEDGER SALES INVOICE CLEAN
-- One row per sales invoice
-- =========================================================

CREATE OR REPLACE VIEW v_fli_sales_invoice_clean AS
SELECT si.invoice_id, si.account_id, a.account_name, a.account_type, a.currency,
si.issue_date, si.total_amount, UPPER(TRIM(si.payment_status)) AS payment_status,
CASE WHEN si.issue_date IS NULL THEN 'MISSING ISSUE DATE'
WHEN si.total_amount IS NULL THEN 'MISSING AMOUNT'
WHEN si.total_amount < 0 THEN 'NEGATIVE INVOICE AMOUNT'
ELSE 'VALID' END AS data_check
FROM fli_sales_invoices si
LEFT JOIN fli_accounts a ON si.account_id = a.account_id;


-- =========================================================
-- 2. FINANCIAL LEDGER VENDOR BILL CLEAN
-- One row per vendor bill
-- =========================================================

CREATE OR REPLACE VIEW v_fli_vendor_bill_clean AS
SELECT vb.bill_id, vb.account_id, a.account_name, 
a.account_type, a.currency, vb.due_date, vb.amount_due,
UPPER(TRIM(vb.payment_status)) AS payment_status,
CASE WHEN vb.due_date IS NULL THEN 'MISSING DUE DATE'
WHEN vb.amount_due IS NULL THEN 'MISSING AMOUNT'
WHEN vb.amount_due < 0 THEN 'NEGATIVE BILL AMOUNT'
ELSE 'VALID' END AS data_check
FROM fli_vendor_bills vb
LEFT JOIN fli_accounts a ON vb.account_id = a.account_id;


-- =========================================================
-- 3. FINANCIAL LEDGER PAYMENT CLEAN
-- One row per payment; invoice and bill references kept
-- separate to avoid multiplying payment amounts.
-- =========================================================

CREATE OR REPLACE VIEW v_fli_payment_clean AS
SELECT p.payment_id, p.invoice_id, p.bill_id, p.amount, p.payment_date,
p.payment_method, p.transaction_fee, si.account_id AS invoice_account_id,
ia.account_name AS invoice_account_name, ia.currency AS invoice_currency,
vb.account_id AS bill_account_id, ba.account_name AS bill_account_name,
ba.currency AS bill_currency,

CASE WHEN p.invoice_id IS NOT NULL AND p.bill_id IS NOT NULL THEN 'INVOICE AND BILL'
WHEN p.invoice_id IS NOT NULL THEN 'INVOICE ONLY'
WHEN p.bill_id IS NOT NULL THEN 'BILL ONLY'
ELSE 'UNASSIGNED' END AS payment_reference_type,

CASE WHEN p.invoice_id IS NOT NULL AND p.bill_id IS NOT NULL
AND si.account_id = vb.account_id THEN 'SAME ACCOUNT'
WHEN p.invoice_id IS NOT NULL AND p.bill_id IS NOT NULL
AND si.account_id <> vb.account_id THEN 'DIFFERENT ACCOUNTS'
WHEN p.invoice_id IS NOT NULL AND p.bill_id IS NOT NULL THEN 'ACCOUNT REFERENCE REVIEW'
ELSE 'NOT APPLICABLE' END AS account_match_check,

CASE WHEN p.payment_date IS NULL THEN 'MISSING PAYMENT DATE'
WHEN p.amount IS NULL THEN 'MISSING PAYMENT AMOUNT'
WHEN p.amount < 0 THEN 'NEGATIVE PAYMENT AMOUNT'
WHEN p.invoice_id IS NULL AND p.bill_id IS NULL THEN 'UNASSIGNED PAYMENT'
ELSE 'VALID' END AS data_check
FROM fli_payments p
LEFT JOIN fli_sales_invoices si ON p.invoice_id = si.invoice_id
LEFT JOIN fli_accounts ia ON si.account_id = ia.account_id
LEFT JOIN fli_vendor_bills vb ON p.bill_id = vb.bill_id
LEFT JOIN fli_accounts ba ON vb.account_id = ba.account_id;


-- =========================================================
-- 4. FINANCIAL LEDGER BANK STATEMENT CLEAN
-- Preserve raw transaction signs. Do not auto-correct.
-- =========================================================

CREATE OR REPLACE VIEW v_fli_bank_statement_clean AS
SELECT bs.transaction_id, bs.account_id, a.account_name, a.account_type, a.currency,
bs.transaction_date, UPPER(TRIM(bs.transaction_type)) AS transaction_type,
bs.transaction_amount AS raw_transaction_amount, bs.balance_after_transaction,

CASE WHEN UPPER(TRIM(bs.transaction_type)) = 'DEPOSIT'
AND bs.transaction_amount > 0 THEN 'SIGN CONSISTENT'
WHEN UPPER(TRIM(bs.transaction_type)) = 'WITHDRAWAL'
AND bs.transaction_amount < 0 THEN 'SIGN CONSISTENT'
WHEN UPPER(TRIM(bs.transaction_type)) IN ('DEPOSIT', 'WITHDRAWAL') THEN 'SIGN INCONSISTENT'
WHEN UPPER(TRIM(bs.transaction_type)) = 'TRANSFER' THEN 'TRANSFER - REVIEW'
ELSE 'UNKNOWN TYPE - REVIEW' END AS sign_check,

CASE WHEN bs.transaction_date IS NULL THEN 'MISSING DATE'
WHEN bs.transaction_amount IS NULL THEN 'MISSING AMOUNT'
WHEN bs.transaction_type IS NULL THEN 'MISSING TYPE'
ELSE 'PRESENT' END AS data_check
FROM fli_bank_statements bs
LEFT JOIN fli_accounts a ON bs.account_id = a.account_id;


-- =========================================================
-- 5. FINANCIAL LEDGER ADJUSTMENT CLEAN
-- Preserve raw signs; accounting meaning is unverified.
-- =========================================================

CREATE OR REPLACE VIEW v_fli_adjustment_clean AS
SELECT fa.adjustment_id, fa.account_id, a.account_name, a.account_type, 
a.currency, fa.adjustment_date, fa.adjustment_amount, fa.adjustment_reason,
CASE WHEN fa.adjustment_amount < 0 THEN 'NEGATIVE'
WHEN fa.adjustment_amount > 0 THEN 'POSITIVE'
WHEN fa.adjustment_amount = 0 THEN 'ZERO'
ELSE 'MISSING AMOUNT' END AS amount_sign,
CASE WHEN fa.adjustment_date IS NULL THEN 'MISSING DATE'
WHEN fa.adjustment_amount IS NULL THEN 'MISSING AMOUNT'
WHEN fa.account_id IS NULL THEN 'MISSING ACCOUNT'
ELSE 'PRESENT' END AS data_check
FROM fli_financial_adjustments fa
LEFT JOIN fli_accounts a ON fa.account_id = a.account_id;


-- =========================================================
-- 6. ACCOUNT-LEVEL FINANCIAL LEDGER SUMMARY
-- One row per account. Payment references are separated.
-- Do not add invoice-linked and bill-linked payments together.
-- =========================================================

CREATE OR REPLACE VIEW v_fli_account_summary AS
SELECT a.account_id, a.account_name, a.account_type, a.currency,
a.balance AS recorded_account_balance,
COALESCE(si.invoice_count, 0) AS sales_invoice_count,
COALESCE(si.total_invoiced, 0) AS total_sales_invoiced,
COALESCE(vb.bill_count, 0) AS vendor_bill_count,
COALESCE(vb.total_billed, 0) AS total_vendor_billed,
COALESCE(pi.invoice_linked_payment_count, 0) AS invoice_linked_payment_count,
COALESCE(pi.invoice_linked_payment_amount, 0) AS invoice_linked_payment_amount,
COALESCE(pb.bill_linked_payment_count, 0) AS bill_linked_payment_count,
COALESCE(pb.bill_linked_payment_amount, 0) AS bill_linked_payment_amount,
COALESCE(bs.bank_transaction_count, 0) AS bank_transaction_count,
COALESCE(bs.raw_signed_transaction_total, 0) AS raw_signed_bank_transaction_total,
COALESCE(bs.sign_inconsistent_count, 0) AS bank_sign_inconsistent_count,
COALESCE(adj.adjustment_count, 0) AS adjustment_count,
COALESCE(adj.raw_adjustment_total, 0) AS raw_adjustment_total
FROM fli_accounts a

LEFT JOIN (SELECT account_id,
COUNT(*) AS invoice_count,
SUM(total_amount) AS total_invoiced
FROM fli_sales_invoices
GROUP BY account_id
) si ON a.account_id = si.account_id

LEFT JOIN (SELECT account_id,
COUNT(*) AS bill_count,
SUM(amount_due) AS total_billed
FROM fli_vendor_bills
GROUP BY account_id) vb ON a.account_id = vb.account_id

LEFT JOIN (SELECT si.account_id,
COUNT(*) AS invoice_linked_payment_count,
SUM(p.amount) AS invoice_linked_payment_amount
FROM fli_payments p
INNER JOIN fli_sales_invoices si ON p.invoice_id = si.invoice_id
GROUP BY si.account_id) pi ON a.account_id = pi.account_id

LEFT JOIN (SELECT vb.account_id,
COUNT(*) AS bill_linked_payment_count,
SUM(p.amount) AS bill_linked_payment_amount
FROM fli_payments p
INNER JOIN fli_vendor_bills vb ON p.bill_id = vb.bill_id
GROUP BY vb.account_id) pb ON a.account_id = pb.account_id

LEFT JOIN (SELECT account_id,
COUNT(*) AS bank_transaction_count,
SUM(transaction_amount) AS raw_signed_transaction_total,
SUM(CASE WHEN (UPPER(TRIM(transaction_type)) = 'DEPOSIT'
AND transaction_amount <= 0) OR (UPPER(TRIM(transaction_type)) = 'WITHDRAWAL'
AND transaction_amount >= 0) THEN 1 ELSE 0 END) AS sign_inconsistent_count
FROM fli_bank_statements
GROUP BY account_id) bs ON a.account_id = bs.account_id

LEFT JOIN (SELECT account_id,
COUNT(*) AS adjustment_count,
SUM(adjustment_amount) AS raw_adjustment_total
FROM fli_financial_adjustments
GROUP BY account_id) adj ON a.account_id = adj.account_id;


-- =========================================================
-- 7. MONTHLY SALES INVOICE SUMMARY
-- =========================================================

CREATE OR REPLACE VIEW v_fli_monthly_sales_summary AS
SELECT DATE_FORMAT(issue_date, '%Y-%m') AS invoice_month,
COUNT(*) AS invoice_count,
COUNT(DISTINCT account_id) AS active_accounts,
SUM(total_amount) AS total_invoiced,
AVG(total_amount) AS average_invoice_amount
FROM fli_sales_invoices
WHERE issue_date IS NOT NULL
GROUP BY DATE_FORMAT(issue_date, '%Y-%m');


-- =========================================================
-- 8. MONTHLY VENDOR BILL SUMMARY
-- =========================================================

CREATE OR REPLACE VIEW v_fli_monthly_bill_summary AS
SELECT DATE_FORMAT(due_date, '%Y-%m') AS bill_due_month,
COUNT(*) AS bill_count,
COUNT(DISTINCT account_id) AS active_accounts,
SUM(amount_due) AS total_billed,
AVG(amount_due) AS average_bill_amount
FROM fli_vendor_bills
WHERE due_date IS NOT NULL
GROUP BY DATE_FORMAT(due_date, '%Y-%m');


-- =========================================================
-- 9. MONTHLY PAYMENT SUMMARY
-- One row per payment month; each payment counted once.
-- =========================================================

CREATE OR REPLACE VIEW v_fli_monthly_payment_summary AS
SELECT DATE_FORMAT(payment_date, '%Y-%m') AS payment_month,
COUNT(*) AS payment_count,
COUNT(DISTINCT invoice_id) AS invoices_referenced,
COUNT(DISTINCT bill_id) AS bills_referenced,
SUM(amount) AS total_payment_amount,
AVG(amount) AS average_payment_amount,
SUM(transaction_fee) AS total_transaction_fees,
SUM(CASE WHEN invoice_id IS NOT NULL THEN 1 ELSE 0 END) AS invoice_linked_payment_rows,
SUM(CASE WHEN bill_id IS NOT NULL THEN 1 ELSE 0 END) AS bill_linked_payment_rows,
SUM(CASE WHEN invoice_id IS NULL AND bill_id IS NULL THEN 1
ELSE 0 END) AS unassigned_payment_rows
FROM fli_payments
WHERE payment_date IS NOT NULL
GROUP BY DATE_FORMAT(payment_date, '%Y-%m');


-- =========================================================
-- 10. MONTHLY BANK STATEMENT SUMMARY
-- Raw signed totals only; not a trusted cash-flow KPI.
-- =========================================================

CREATE OR REPLACE VIEW v_fli_monthly_bank_summary AS
SELECT DATE_FORMAT(transaction_date, '%Y-%m') AS transaction_month,
UPPER(TRIM(transaction_type)) AS transaction_type,
COUNT(*) AS transaction_count,
SUM(transaction_amount) AS raw_signed_transaction_total,
AVG(transaction_amount) AS average_raw_transaction_amount,
SUM(CASE WHEN (UPPER(TRIM(transaction_type)) = 'DEPOSIT'
AND transaction_amount <= 0) OR (UPPER(TRIM(transaction_type)) = 'WITHDRAWAL'
AND transaction_amount >= 0) THEN 1 ELSE 0 END) AS sign_inconsistent_count
FROM fli_bank_statements
WHERE transaction_date IS NOT NULL
GROUP BY DATE_FORMAT(transaction_date, '%Y-%m'), UPPER(TRIM(transaction_type));


-- =========================================================
-- 11. MONTHLY FINANCIAL ADJUSTMENT SUMMARY
-- Raw signed amounts; accounting interpretation unverified.
-- =========================================================

CREATE OR REPLACE VIEW v_fli_monthly_adjustment_summary AS
SELECT DATE_FORMAT(adjustment_date, '%Y-%m') AS adjustment_month,
COUNT(*) AS adjustment_count, SUM(adjustment_amount) AS raw_adjustment_total,
SUM(CASE WHEN adjustment_amount < 0 THEN 1 ELSE 0 END) AS negative_adjustment_count,
SUM(CASE WHEN adjustment_amount > 0 THEN 1 ELSE 0 END ) AS positive_adjustment_count,
AVG(adjustment_amount) AS average_adjustment_amount
FROM fli_financial_adjustments
WHERE adjustment_date IS NOT NULL
GROUP BY DATE_FORMAT(adjustment_date, '%Y-%m');
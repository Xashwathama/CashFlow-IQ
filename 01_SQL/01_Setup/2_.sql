-- Relationship validation query
USE cashflow_iq;

SELECT
    'invoices.customer_id -> customers.customer_id' AS relationship_name,
    COUNT(*) AS unmatched_ids
FROM invoices c
LEFT JOIN customers p
    ON c.customer_id = p.customer_id
WHERE p.customer_id IS NULL

UNION ALL

SELECT
    'payments.customer_id -> customers.customer_id',
    COUNT(*)
FROM payments c
LEFT JOIN customers p
    ON c.customer_id = p.customer_id
WHERE p.customer_id IS NULL

UNION ALL

SELECT
    'payment_applications.payment_id -> payments.payment_id',
    COUNT(*)
FROM payment_applications c
LEFT JOIN payments p
    ON c.payment_id = p.payment_id
WHERE p.payment_id IS NULL

UNION ALL

SELECT
    'payment_applications.invoice_id -> invoices.invoice_id',
    COUNT(*)
FROM payment_applications c
LEFT JOIN invoices p
    ON c.invoice_id = p.invoice_id
WHERE p.invoice_id IS NULL

UNION ALL

SELECT
    'disputes.invoice_id -> invoices.invoice_id',
    COUNT(*)
FROM disputes c
LEFT JOIN invoices p
    ON c.invoice_id = p.invoice_id
WHERE p.invoice_id IS NULL

UNION ALL

SELECT
    'disputes.customer_id -> customers.customer_id',
    COUNT(*)
FROM disputes c
LEFT JOIN customers p
    ON c.customer_id = p.customer_id
WHERE p.customer_id IS NULL

UNION ALL

SELECT
    'collection_activity.invoice_id -> invoices.invoice_id',
    COUNT(*)
FROM collection_activity c
LEFT JOIN invoices p
    ON c.invoice_id = p.invoice_id
WHERE p.invoice_id IS NULL

UNION ALL

SELECT
    'collection_activity.customer_id -> customers.customer_id',
    COUNT(*)
FROM collection_activity c
LEFT JOIN customers p
    ON c.customer_id = p.customer_id
WHERE p.customer_id IS NULL

UNION ALL

SELECT
    'fli_bank_statements.account_id -> fli_accounts.id',
    COUNT(*)
FROM fli_bank_statements c
LEFT JOIN fli_accounts p
    ON c.account_id = p.id
WHERE p.id IS NULL

UNION ALL

SELECT
    'fli_sales_invoices.account_id -> fli_accounts.id',
    COUNT(*)
FROM fli_sales_invoices c
LEFT JOIN fli_accounts p
    ON c.account_id = p.id
WHERE p.id IS NULL

UNION ALL

SELECT
    'fli_vendor_bills.account_id -> fli_accounts.id',
    COUNT(*)
FROM fli_vendor_bills c
LEFT JOIN fli_accounts p
    ON c.account_id = p.id
WHERE p.id IS NULL;



--------------------------------------------------------------------------------------------------
-- Check NULL foreign-key values
SELECT 'invoices.customer_id' AS column_name,
       COUNT(*) AS null_count
FROM invoices WHERE customer_id IS NULL

UNION ALL
SELECT 'payments.customer_id', COUNT(*)
FROM payments WHERE customer_id IS NULL

UNION ALL
SELECT 'payment_applications.payment_id', COUNT(*)
FROM payment_applications WHERE payment_id IS NULL

UNION ALL
SELECT 'payment_applications.invoice_id', COUNT(*)
FROM payment_applications WHERE invoice_id IS NULL

UNION ALL
SELECT 'disputes.invoice_id', COUNT(*)
FROM disputes WHERE invoice_id IS NULL

UNION ALL
SELECT 'disputes.customer_id', COUNT(*)
FROM disputes WHERE customer_id IS NULL

UNION ALL
SELECT 'collection_activity.invoice_id', COUNT(*)
FROM collection_activity WHERE invoice_id IS NULL

UNION ALL
SELECT 'collection_activity.customer_id', COUNT(*)
FROM collection_activity WHERE customer_id IS NULL

UNION ALL
SELECT 'fli_bank_statements.account_id', COUNT(*)
FROM fli_bank_statements WHERE account_id IS NULL

UNION ALL
SELECT 'fli_sales_invoices.account_id', COUNT(*)
FROM fli_sales_invoices WHERE account_id IS NULL

UNION ALL
SELECT 'fli_vendor_bills.account_id', COUNT(*)
FROM fli_vendor_bills WHERE account_id IS NULL;
#All 11 tested foreign-key columns also have zero NULL values.


--------------------------------------------------------------------------------------------------
#Investigate FLI payment relationships.
SELECT
    COUNT(*) AS total_payments,
    SUM(invoice_id IS NOT NULL) AS invoice_id_present,
    SUM(bill_id IS NOT NULL) AS bill_id_present,
    SUM(invoice_id IS NULL AND bill_id IS NULL) AS both_missing
FROM fli_payments;


-------------------------------------------------
-- Check actual ID matches
SELECT
    COUNT(*) AS total_records,

    SUM(fp.invoice_id IS NOT NULL) AS invoice_ids_present,

    SUM(
        fp.invoice_id IS NOT NULL
        AND si.id IS NOT NULL
    ) AS matched_invoice_ids,

    SUM(
        fp.invoice_id IS NOT NULL
        AND si.id IS NULL
    ) AS unmatched_invoice_ids,

    SUM(fp.bill_id IS NOT NULL) AS bill_ids_present,

    SUM(
        fp.bill_id IS NOT NULL
        AND vb.id IS NOT NULL
    ) AS matched_bill_ids,

    SUM(
        fp.bill_id IS NOT NULL
        AND vb.id IS NULL
    ) AS unmatched_bill_ids

FROM fli_payments fp

LEFT JOIN fli_sales_invoices si
    ON fp.invoice_id = si.id

LEFT JOIN fli_vendor_bills vb
    ON fp.bill_id = vb.id;
#All FLI payment references match their parent records.
    
    
--------------------------------------------------------------------------------------------------   
-- Add Foreign Key Constraints
USE cashflow_iq;

-- VISTA AR relationships
ALTER TABLE invoices
ADD CONSTRAINT fk_invoices_customers
FOREIGN KEY (customer_id) REFERENCES customers(customer_id);

ALTER TABLE payments
ADD CONSTRAINT fk_payments_customers
FOREIGN KEY (customer_id) REFERENCES customers(customer_id);

ALTER TABLE payment_applications
ADD CONSTRAINT fk_app_payments
FOREIGN KEY (payment_id) REFERENCES payments(payment_id);

ALTER TABLE payment_applications
ADD CONSTRAINT fk_app_invoices
FOREIGN KEY (invoice_id) REFERENCES invoices(invoice_id);

ALTER TABLE disputes
ADD CONSTRAINT fk_disputes_invoices
FOREIGN KEY (invoice_id) REFERENCES invoices(invoice_id);

ALTER TABLE disputes
ADD CONSTRAINT fk_disputes_customers
FOREIGN KEY (customer_id) REFERENCES customers(customer_id);

ALTER TABLE collection_activity
ADD CONSTRAINT fk_collection_invoices
FOREIGN KEY (invoice_id) REFERENCES invoices(invoice_id);

ALTER TABLE collection_activity
ADD CONSTRAINT fk_collection_customers
FOREIGN KEY (customer_id) REFERENCES customers(customer_id);

-- Financial Ledger relationships
ALTER TABLE fli_bank_statements
ADD CONSTRAINT fk_bank_accounts
FOREIGN KEY (account_id) REFERENCES fli_accounts(id);

ALTER TABLE fli_sales_invoices
ADD CONSTRAINT fk_sales_accounts
FOREIGN KEY (account_id) REFERENCES fli_accounts(id);

ALTER TABLE fli_vendor_bills
ADD CONSTRAINT fk_vendor_accounts
FOREIGN KEY (account_id) REFERENCES fli_accounts(id);

ALTER TABLE fli_payments
ADD CONSTRAINT fk_fli_payment_invoices
FOREIGN KEY (invoice_id) REFERENCES fli_sales_invoices(id);

ALTER TABLE fli_payments
ADD CONSTRAINT fk_fli_payment_bills
FOREIGN KEY (bill_id) REFERENCES fli_vendor_bills(id);    
    
-------------------------------------------------   
-- Verify Foreign Key Constraints
SELECT
    TABLE_NAME,
    CONSTRAINT_NAME,
    COLUMN_NAME,
    REFERENCED_TABLE_NAME,
    REFERENCED_COLUMN_NAME
FROM information_schema.KEY_COLUMN_USAGE
WHERE TABLE_SCHEMA = 'cashflow_iq'
  AND REFERENCED_TABLE_NAME IS NOT NULL
ORDER BY TABLE_NAME, CONSTRAINT_NAME;


--------------------------------------------------------------------------------------------------
-- Database Indexing
SELECT
    TABLE_NAME,
    INDEX_NAME,
    GROUP_CONCAT(COLUMN_NAME ORDER BY SEQ_IN_INDEX) AS indexed_columns
FROM information_schema.STATISTICS
WHERE TABLE_SCHEMA = 'cashflow_iq'
GROUP BY TABLE_NAME, INDEX_NAME
ORDER BY TABLE_NAME, INDEX_NAME;    



--------------------------------------------------------------------------------------------------
-- Create Performance Indexes:
USE cashflow_iq;

-- VISTA AR
CREATE INDEX idx_invoices_invoice_date
ON invoices(invoice_date);

CREATE INDEX idx_invoices_due_date
ON invoices(due_date);

CREATE INDEX idx_payments_payment_date
ON payments(payment_date);

CREATE INDEX idx_applications_applied_date
ON payment_applications(applied_date);

CREATE INDEX idx_collection_activity_date
ON collection_activity(activity_date);

CREATE INDEX idx_disputes_dispute_date
ON disputes(dispute_date);

-- Financial Ledger
CREATE INDEX idx_bank_transaction_date
ON fli_bank_statements(transaction_date);

CREATE INDEX idx_adjustments_date
ON fli_financial_adjustments(adjustment_date);

CREATE INDEX idx_sales_invoice_issue_date
ON fli_sales_invoices(issue_date);

CREATE INDEX idx_vendor_bills_due_date
ON fli_vendor_bills(due_date);

-- AP Supplementary
CREATE INDEX idx_ap_invoice_date
ON ap_supplementary(invoice_date);

CREATE INDEX idx_ap_due_date
ON ap_supplementary(due_date);


-- SQL Data Validation

SELECT 'customers' AS table_name, COUNT(*) AS total_rows FROM customers
UNION ALL SELECT 'invoices', COUNT(*) FROM invoices
UNION ALL SELECT 'payments', COUNT(*) FROM payments
UNION ALL SELECT 'payment_applications', COUNT(*) FROM payment_applications
UNION ALL SELECT 'disputes', COUNT(*) FROM disputes
UNION ALL SELECT 'collection_activity', COUNT(*) FROM collection_activity
UNION ALL SELECT 'dim_date', COUNT(*) FROM dim_date
UNION ALL SELECT 'fli_accounts', COUNT(*) FROM fli_accounts
UNION ALL SELECT 'fli_bank_statements', COUNT(*) FROM fli_bank_statements
UNION ALL SELECT 'fli_financial_adjustments', COUNT(*) FROM fli_financial_adjustments
UNION ALL SELECT 'fli_payments', COUNT(*) FROM fli_payments
UNION ALL SELECT 'fli_sales_invoices', COUNT(*) FROM fli_sales_invoices
UNION ALL SELECT 'fli_vendor_bills', COUNT(*) FROM fli_vendor_bills
UNION ALL SELECT 'ap_supplementary', COUNT(*) FROM ap_supplementary;
#Cashflow_iq's SQL database setup is complete here.
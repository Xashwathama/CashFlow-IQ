-- CREATING

CREATE DATABASE cashflow_iq;
USE cashflow_iq;
SELECT DATABASE();


-- Create table structures of VISTA_AR 7 taables.
CREATE TABLE customers (
customer_id INT PRIMARY KEY,
customer_name VARCHAR(50),
segment VARCHAR(50),
region VARCHAR(50),
payment_terms_days INT,
credit_limit DECIMAL(15,2),
onboard_date DATE,
assigned_analyst VARCHAR(50)
);

CREATE TABLE invoices (
    invoice_id INT PRIMARY KEY,
    customer_id INT,
    invoice_date DATE,
    due_date DATE,
    invoice_amount DECIMAL(15,2),
    po_number VARCHAR(100),
    currency VARCHAR(10)
);

CREATE TABLE payments (
    payment_id INT PRIMARY KEY,
    customer_id INT,
    payment_date DATE,
    payment_amount DECIMAL(15,2),
    payment_method VARCHAR(50),
    remittance_reference VARCHAR(100),
    remittance_quality VARCHAR(50),
    unapplied_amount DECIMAL(15,2)
);

CREATE TABLE payment_applications (
    application_id INT PRIMARY KEY,
    payment_id INT,
    invoice_id INT,
    applied_amount DECIMAL(15,2),
    applied_date DATE
);

CREATE TABLE disputes (
    dispute_id INT PRIMARY KEY,
    invoice_id INT,
    customer_id INT,
    dispute_date DATE,
    reason_code VARCHAR(100),
    amount_disputed DECIMAL(15,2),
    resolved_date DATE,
    status VARCHAR(50)
);

CREATE TABLE collection_activity (
    activity_id INT PRIMARY KEY,
    invoice_id INT,
    customer_id INT,
    activity_date DATE,
    activity_type VARCHAR(100),
    analyst VARCHAR(100),
    outcome VARCHAR(100),
    promise_to_pay_date DATE
);

CREATE TABLE dim_date (
    date_key DATE PRIMARY KEY, 
    year INT,
    quarter VARCHAR(10),
    month_num INT,
    month_name VARCHAR(20),
    `year_month` VARCHAR(10),
    day_of_month INT,
    day_name VARCHAR(20),
    is_weekend BOOLEAN,
    is_month_end BOOLEAN,
    is_quarter_end BOOLEAN
);

DROP TABLE dim_date;


---------------------------------------------
-- Create table structures of Financial_Ledger 6 taables.
CREATE TABLE fli_accounts (
    id INT PRIMARY KEY,
    account_name VARCHAR(150),
    account_type VARCHAR(100),
    balance DECIMAL(15,2),
    currency VARCHAR(10)
);

CREATE TABLE fli_bank_statements (
    id INT PRIMARY KEY,
    account_id INT,
    transaction_amount DECIMAL(15,2),
    transaction_date DATE,
    transaction_type VARCHAR(50),
    balance_after_transaction DECIMAL(15,2)
);

CREATE TABLE fli_financial_adjustments (
    id INT PRIMARY KEY,
    account_id INT,
    adjustment_amount DECIMAL(15,2),
    adjustment_reason VARCHAR(255),
    adjustment_date DATE
);

CREATE TABLE fli_payments (
    id INT PRIMARY KEY,
    invoice_id INT,
    bill_id INT,
    amount DECIMAL(15,2),
    payment_date DATE,
    payment_method VARCHAR(50),
    transaction_fee DECIMAL(15,2)
);

CREATE TABLE fli_sales_invoices (
    id INT PRIMARY KEY,
    account_id INT,
    total_amount DECIMAL(15,2),
    issue_date DATE,
    payment_status VARCHAR(50)
);

CREATE TABLE fli_vendor_bills (
    id INT PRIMARY KEY,
    account_id INT,
    amount_due DECIMAL(15,2),
    due_date DATE,
    payment_status VARCHAR(50)
);


---------------------------------------------
-- Create table structures of AP_Supplementary taable.
CREATE TABLE ap_supplementary (
    apid INT PRIMARY KEY,
    vendor VARCHAR(150),
    invoice_date DATE,
    due_date DATE,
    amount DECIMAL(15,2),
    currency VARCHAR(10),
    status VARCHAR(50),
    paid_date DATE,
    terms VARCHAR(100)
);

SHOW TABLES;
SELECT DATABASE();
SELECT * FROM customers;

#Toubleshooting the importing issue
SHOW VARIABLES LIKE 'local_infile';
SHOW GLOBAL VARIABLES LIKE 'local_infile';
SHOW VARIABLES LIKE 'secure_file_priv';

LOAD DATA LOCAL INFILE
"C:/path/to/CashFlow-IQ/04_Cleaned_Data/VISTA_AR/customers_cleaned.csv"
INTO TABLE customers
FIELDS TERMINATED BY ','
ENCLOSED BY '"'
LINES TERMINATED BY '\n'
IGNORE 1 ROWS;

#Test the connction which is establish.
SHOW SESSION VARIABLES LIKE 'local_infile';

TRUNCATE TABLE customers;
DESCRIBE customers;



---------------------------------------------------------------------------------------------------
-- ALTERING 

-- Correct the ID datatype
ALTER TABLE customers
MODIFY customer_id VARCHAR(10) NOT NULL;

SELECT customer_id, customer_name, onboard_date
FROM customers
LIMIT 5;


--------------------------------------------------
-- Fix MySQL ID data types.
USE cashflow_iq;
-- Collection Activity
ALTER TABLE collection_activity
MODIFY activity_id VARCHAR(20),
MODIFY invoice_id VARCHAR(20),
MODIFY customer_id VARCHAR(10);

-- Disputes
ALTER TABLE disputes
MODIFY dispute_id VARCHAR(20),
MODIFY invoice_id VARCHAR(20),
MODIFY customer_id VARCHAR(10);

-- Invoices
ALTER TABLE invoices
MODIFY invoice_id VARCHAR(20),
MODIFY customer_id VARCHAR(10);

-- Payments
ALTER TABLE payments
MODIFY payment_id VARCHAR(20),
MODIFY customer_id VARCHAR(10);

-- Payment Applications
ALTER TABLE payment_applications
MODIFY application_id VARCHAR(20),
MODIFY payment_id VARCHAR(20),
MODIFY invoice_id VARCHAR(20);

-- AP Supplementary
ALTER TABLE ap_supplementary
MODIFY apid VARCHAR(20);


--------------------------------------------------------------------------------------------------
-- Imported VISTA_AR csv files via CLI, Now check.
USE cashflow_iq;
SELECT 'customers' AS table_name, COUNT(*) AS total FROM customers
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

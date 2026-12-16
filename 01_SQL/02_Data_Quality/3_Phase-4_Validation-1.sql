----------- Phase 4 — Business-Level Validation ----------

-- Validate Payment Allocation Reconciliation

/*
Business question:
Does every payment's recorded amount reconcile with the amount applied to invoices 
plus the unapplied balance?

The expected relationship is: {Payment Amount} = {Applied Amount} + {Unapplied Amount} 
*/

WITH application_summary AS (
    SELECT
        payment_id,
        SUM(applied_amount) AS total_applied
    FROM payment_applications
    GROUP BY payment_id
)
SELECT
    COUNT(*) AS total_payments,
    SUM(p.payment_amount) AS total_payment_amount,
    SUM(COALESCE(a.total_applied, 0)) AS total_applied_amount,
    SUM(p.unapplied_amount) AS total_unapplied_amount,

    SUM(
        CASE
            WHEN ABS(
                p.payment_amount
                - COALESCE(a.total_applied, 0)
                - p.unapplied_amount
            ) > 0.01
            THEN 1 ELSE 0
        END
    ) AS reconciliation_failures

FROM payments p
LEFT JOIN application_summary a
    ON p.payment_id = a.payment_id;
#All 19,314 payments reconcile.


--------------------------------------------------------------------------------------------------
-- Validate Invoice Outstanding Balances

# Business question: Are invoice balances calculated correctly after considering applied payments?
SELECT
    COUNT(*) AS total_invoices,

    SUM(i.invoice_amount) AS total_invoiced,

    SUM(COALESCE(p.total_applied, 0)) AS total_applied,

    SUM(
        i.invoice_amount - COALESCE(p.total_applied, 0)
    ) AS calculated_outstanding,

    SUM(
        CASE
            WHEN COALESCE(p.total_applied, 0) > i.invoice_amount
            THEN 1 ELSE 0
        END
    ) AS overpaid_invoices

FROM invoices i
LEFT JOIN (
    SELECT
        invoice_id,
        SUM(applied_amount) AS total_applied
    FROM payment_applications
    GROUP BY invoice_id
) p
    ON i.invoice_id = p.invoice_id;



-- Investigate overpaid invoices
SELECT
    i.invoice_id,
    i.customer_id,
    i.invoice_amount,
    SUM(pa.applied_amount) AS total_applied,
    SUM(pa.applied_amount) - i.invoice_amount AS overpaid_amount
FROM invoices i
JOIN payment_applications pa
    ON i.invoice_id = pa.invoice_id
GROUP BY
    i.invoice_id,
    i.customer_id,
    i.invoice_amount
HAVING SUM(pa.applied_amount) > i.invoice_amount
ORDER BY overpaid_amount DESC;
/*Findings - 
1. Every listed invoice has total_applied > invoice_amount
2. The largest visible overpayment is 37,359.41 for INV-0029399
3. Several customers have multiple overpaid invoices.
*/



---------------------------------------------------------------------------------------------------
USE cashflow_iq;
# Investigation 1 – Trace payment applications:
SELECT 
i.invoice_id, i.customer_id AS invoice_customer,
pa.application_id, pa.payment_id, pa.applied_amount,
p.customer_id AS payment_customer, p.payment_amount, p.unapplied_amount,

CASE WHEN i.customer_id <> p.customer_id THEN 'CUSTOMER MISMATCH' ELSE 'SAME CUSTOMER'
END AS customer_check
FROM invoices i
JOIN payment_applications pa ON i.invoice_id = pa.invoice_id
JOIN payments p ON pa.payment_id = p.payment_id
WHERE i.invoice_id IN (
    'INV-0029399',
    'INV-0030642',
    'INV-0030034',
    'INV-0028517',
    'INV-0029886',
    'INV-0030221',
    'INV-0029797'
)
ORDER BY i.invoice_id, pa.payment_id; 
#FINDINGS- Identified the payment and application responsible for each of the seven largest overpayments.


----------------------------------------------------------------------------------------------
# Investigation 2 – Check customer-level mismatches:
SELECT i.invoice_id, i.customer_id AS invoice_customer,
p.payment_id, p.customer_id AS payment_customer, pa.applied_amount
FROM payment_applications pa
JOIN invoices i ON pa.invoice_id = i.invoice_id
JOIN payments p ON pa.payment_id = p.payment_id
WHERE i.customer_id <> p.customer_id
ORDER BY pa.applied_amount DESC;
#This query should not return any records, if it returns- then investigate them individually.
#FINDINGS- No cases where invoice and payment customer IDs differed.


----------------------------------------------------------------------------------------------
# Investigation 3 – Check whether one payment is overallocated:
SELECT p.payment_id, p.customer_id, p.payment_amount,
SUM(pa.applied_amount) AS total_applied, p.unapplied_amount,
SUM(pa.applied_amount) + p.unapplied_amount AS calculated_total,

CASE WHEN SUM(pa.applied_amount) + p.unapplied_amount > p.payment_amount + 0.01
THEN 'OVERALLOCATED' ELSE 'OK'
END AS allocation_status
FROM payments p
JOIN payment_applications pa ON p.payment_id = pa.payment_id
GROUP BY p.payment_id, p.customer_id, p.payment_amount, p.unapplied_amount
HAVING SUM(pa.applied_amount) > p.payment_amount + 0.01
ORDER BY total_applied DESC;
#This checks whether the payment itself has been allocated beyond its available amount.
#FINDINGS- No payments had total applications exceeding their payment amount.


----------------------------------------------------------------------------------------------
# Investigation 4 – Duplicate payment applications:
-- 4A. Same payment applied multiple times to the same invoice
SELECT invoice_id, payment_id, COUNT(*) AS application_count, 
SUM(applied_amount) AS total_applied, 
MIN(applied_amount) AS min_application,
MAX(applied_amount) AS max_application
FROM payment_applications
GROUP BY invoice_id, payment_id
HAVING COUNT(*) > 1
ORDER BY application_count DESC;

-- 4B. Exact duplicate application amounts
SELECT invoice_id, payment_id, applied_amount, COUNT(*) AS duplicate_count
FROM payment_applications
GROUP BY invoice_id, payment_id, applied_amount
HAVING COUNT(*) > 1
ORDER BY duplicate_count DESC;

-- 4C. Duplicate application IDs
SELECT application_id, COUNT(*) AS occurrence_count
FROM payment_applications
GROUP BY application_id
HAVING COUNT(*) > 1;
/*FINDINGS- No duplicate application IDs, repeated invoice-payment pairs, 
or duplicate application amounts were found.*/


----------------------------------------------------------------------------------------------
# Investigation 5 – Trace every overpaid invoice:
SELECT i.invoice_id, i.customer_id, i.invoice_amount,
pa.application_id, pa.payment_id, pa.applied_amount,
p.payment_amount, p.unapplied_amount,
SUM(pa.applied_amount) OVER (PARTITION BY i.invoice_id) AS invoice_total_applied,
SUM(pa.applied_amount) OVER (PARTITION BY i.invoice_id) - i.invoice_amount AS overpaid_amount
FROM invoices i
JOIN payment_applications pa ON i.invoice_id = pa.invoice_id
JOIN payments p ON pa.payment_id = p.payment_id
WHERE i.invoice_id IN (
SELECT invoice_id 
FROM ( SELECT i2.invoice_id
FROM invoices i2
JOIN payment_applications pa2 ON i2.invoice_id = pa2.invoice_id
GROUP BY i2.invoice_id, i2.invoice_amount
HAVING SUM(pa2.applied_amount) > i2.invoice_amount ) AS overpaid )
ORDER BY i.invoice_id, pa.payment_id;
#FINDINGS- Traced all 179 invoice-level overpayment exceptions to their payment applications.


----------------------------------------------------------------------------------------------
# Investigation 6 – Payment allocated across multiple invoices:
SELECT p.payment_id, p.customer_id, p.payment_amount,
COUNT(DISTINCT pa.invoice_id) AS invoice_count, 
COUNT(pa.application_id) AS application_count,
SUM(pa.applied_amount) AS total_applied, p.unapplied_amount,

GROUP_CONCAT(DISTINCT pa.invoice_id 
ORDER BY pa.invoice_id) AS invoice_list
FROM payments p
JOIN payment_applications pa ON p.payment_id = pa.payment_id
GROUP BY p.payment_id, p.customer_id, p.payment_amount, p.unapplied_amount
ORDER BY invoice_count DESC, total_applied DESC;
#FINDINGS- Reviewed payment application records and their invoice allocations across the dataset.


----------------------------------------------------------------------------------------------
# Investigation 7 – Invoices receiving multiple payments:
SELECT i.invoice_id, i.customer_id, i.invoice_amount,
COUNT(DISTINCT pa.payment_id) AS payment_count,
SUM(pa.applied_amount) AS total_applied,
SUM(pa.applied_amount) - i.invoice_amount AS overpaid_amount,

GROUP_CONCAT(DISTINCT pa.payment_id 
ORDER BY pa.payment_id) AS payment_ids
FROM invoices i
JOIN payment_applications pa ON i.invoice_id = pa.invoice_id
GROUP BY i.invoice_id, i.customer_id, i.invoice_amount
HAVING COUNT(DISTINCT pa.payment_id) > 1
ORDER BY overpaid_amount DESC;
#FINDINGS- Reviewed invoices receiving applications from multiple payment IDs.


----------------------------------------------------------------------------------------------
# Investigation 8 – Customer-level overpayment patterns:
SELECT i.customer_id,
COUNT(DISTINCT i.invoice_id) AS overpaid_invoice_count,
SUM(i.invoice_amount) AS total_invoice_amount, 
SUM(x.total_applied) AS total_applied,
SUM(x.total_applied - i.invoice_amount) AS total_overpaid_amount,
MAX(x.total_applied - i.invoice_amount) AS maximum_single_overpayment
FROM invoices i

JOIN ( SELECT invoice_id, SUM(applied_amount) AS total_applied
FROM payment_applications
GROUP BY invoice_id
) x
ON i.invoice_id = x.invoice_id
WHERE x.total_applied > i.invoice_amount
GROUP BY i.customer_id
ORDER BY total_overpaid_amount DESC;
#FINDINGS- Aggregated overpayment exposure by customer; identified 136 affected customers.


----------------------------------------------------------------------------------------------
# Investigation 9 – Overall overpayment financial exposure
SELECT 
COUNT(*) AS overpaid_invoice_count,
SUM(invoice_amount) AS total_invoice_value,
SUM(total_applied) AS total_applied_amount,
SUM(overpaid_amount) AS total_overpayment,
AVG(overpaid_amount) AS average_overpayment,
MAX(overpaid_amount) AS largest_overpayment,
MIN(overpaid_amount) AS smallest_overpayment,

SUM(CASE WHEN overpaid_amount >= 10000 THEN 1 ELSE 0
END
) AS high_value_overpayments,

SUM(CASE WHEN overpaid_amount < 1000 THEN 1 ELSE 0
END
) AS low_value_overpayments

FROM ( SELECT i.invoice_id, i.invoice_amount,
SUM(pa.applied_amount) AS total_applied,
SUM(pa.applied_amount) - i.invoice_amount AS overpaid_amount
FROM invoices i
JOIN payment_applications pa ON i.invoice_id = pa.invoice_id
GROUP BY i.invoice_id, i.invoice_amount
HAVING SUM(pa.applied_amount) > i.invoice_amount
) AS overpayment_summary;
#FINDINGS- Found 179 overpaid invoices with total excess of 464,743.41.


----------------------------------------------------------------------------------------------
# Investigation 10 – Full payment reconciliation
SELECT p.payment_id, p.customer_id, p.payment_amount,
COALESCE(SUM(pa.applied_amount), 0) AS calculated_applied, p.unapplied_amount, 
COALESCE(SUM(pa.applied_amount), 0) + p.unapplied_amount AS calculated_total,
p.payment_amount - (
COALESCE(SUM(pa.applied_amount), 0) + p.unapplied_amount ) AS reconciliation_difference,
CASE WHEN ABS( p.payment_amount - (COALESCE(SUM(pa.applied_amount), 0) + p.unapplied_amount)) 
> 0.01
THEN 'RECONCILIATION FAILURE' ELSE 'OK'
END AS reconciliation_status

FROM payments p
LEFT JOIN payment_applications pa ON p.payment_id = pa.payment_id
GROUP BY p.payment_id, p.customer_id, p.payment_amount, p.unapplied_amount
HAVING ABS( p.payment_amount - (COALESCE(SUM(pa.applied_amount), 0) + p.unapplied_amount)) 
> 0.01
ORDER BY ABS(reconciliation_difference) DESC;
#FINDINGS- Payment totals and application totals reconciled, with no payment-level exceptions.


----------------------------------------------------------------------------------------------
# Investigation 11 – Invalid application records:
-- 11A. Applications referencing nonexistent invoices
SELECT pa.* FROM payment_applications pa
LEFT JOIN invoices i ON pa.invoice_id = i.invoice_id
WHERE i.invoice_id IS NULL;

-- 11B. Applications referencing nonexistent payments
SELECT pa.* FROM payment_applications pa
LEFT JOIN payments p ON pa.payment_id = p.payment_id
WHERE p.payment_id IS NULL;

-- 11C. Zero, negative or NULL application amounts
SELECT * FROM payment_applications
WHERE applied_amount IS NULL OR applied_amount <= 0;

-- 11D. Missing invoice or payment references
SELECT * FROM payment_applications
WHERE invoice_id IS NULL OR payment_id IS NULL;

#FINDINGS- No missing invoice/payment references, invalid application amounts, or orphaned records.



---------------------------------------------------------------------------------------------------
# Query 12 – Verify application count per overpaid invoice: 
WITH invoice_apps AS ( SELECT i.invoice_id, i.invoice_amount,
COUNT(pa.application_id) AS application_count, 
COUNT(DISTINCT pa.payment_id) AS payment_count,
SUM(pa.applied_amount) AS total_applied
FROM invoices i
JOIN payment_applications pa ON i.invoice_id = pa.invoice_id
GROUP BY i.invoice_id, i.invoice_amount
HAVING SUM(pa.applied_amount) > i.invoice_amount
)
SELECT application_count, payment_count,
COUNT(*) AS invoice_count, SUM(total_applied - invoice_amount) AS total_overpayment
FROM invoice_apps
GROUP BY application_count, payment_count
ORDER BY invoice_count DESC;
#FINDINGS- Every overpaid invoice had exactly one application and one associated payment.


----------------------------------------------------------------------------------------------
# Query 13 – Identify single-payment versus multiple-payment overpayments:
WITH invoice_apps AS ( SELECT i.invoice_id, i.customer_id, i.invoice_amount,
COUNT(DISTINCT pa.payment_id) AS payment_count,
SUM(pa.applied_amount) AS total_applied
FROM invoices i
JOIN payment_applications pa ON i.invoice_id = pa.invoice_id
GROUP BY i.invoice_id, i.customer_id, i.invoice_amount
HAVING SUM(pa.applied_amount) > i.invoice_amount
)
SELECT ia.invoice_id, ia.customer_id, ia.invoice_amount, ia.total_applied, 
ia.total_applied - ia.invoice_amount AS overpaid_amount, ia.payment_count,
CASE WHEN ia.payment_count = 1 THEN 'SINGLE PAYMENT' ELSE 'MULTIPLE PAYMENTS'
END AS payment_pattern
FROM invoice_apps ia
ORDER BY overpaid_amount DESC;
#FINDINGS- Retrieved the 179 invoice-level records for detailed exception analysis.


----------------------------------------------------------------------------------------------
# Query 14 – Check whether overpaid invoices share payments with other invoices:
SELECT pa.invoice_id, pa.payment_id, pa.applied_amount,
i.customer_id, i.invoice_amount,
p.payment_amount, p.unapplied_amount,
x.invoice_count, x.total_payment_applied, 
x.total_payment_applied - p.payment_amount AS payment_difference, x.invoice_list
FROM payment_applications pa
JOIN invoices i ON pa.invoice_id = i.invoice_id
JOIN payments p ON pa.payment_id = p.payment_id

JOIN (SELECT payment_id,
COUNT(DISTINCT invoice_id) AS invoice_count,
SUM(applied_amount) AS total_payment_applied,
GROUP_CONCAT(
DISTINCT invoice_id 
ORDER BY invoice_id) AS invoice_list
FROM payment_applications
GROUP BY payment_id
) x
ON pa.payment_id = x.payment_id
WHERE pa.payment_id IN (
    'PMT-0012116',
    'PMT-0012703',
    'PMT-0012421',
    'PMT-0011678',
    'PMT-0012359',
    'PMT-0012503',
    'PMT-0012311'
)
ORDER BY pa.payment_id, pa.invoice_id;
/*FINDINGS- Confirmed that some payments fund multiple invoices, 
while certain individual invoice allocations still exceed invoice values.*/


----------------------------------------------------------------------------------------------
# Query 15 – Rank customers by overpayment frequency:
WITH overpaid AS ( SELECT i.customer_id, i.invoice_id,
SUM(pa.applied_amount) - i.invoice_amount AS overpaid_amount
FROM invoices i
JOIN payment_applications pa ON i.invoice_id = pa.invoice_id
GROUP BY i.customer_id, i.invoice_id, i.invoice_amount
HAVING SUM(pa.applied_amount) > i.invoice_amount
)
SELECT customer_id,
COUNT(*) AS overpaid_invoices,
SUM(overpaid_amount) AS total_overpayment,
AVG(overpaid_amount) AS average_overpayment,
MAX(overpaid_amount) AS largest_overpayment
FROM overpaid
GROUP BY customer_id
HAVING COUNT(*) >= 2
ORDER BY total_overpayment DESC
LIMIT 20;
#FINDINGS- Identified customers with multiple overpaid invoices and ranked their cumulative exposure.


----------------------------------------------------------------------------------------------
# Query 16 – Inspect the six highest-value cases
SELECT i.invoice_id, i.customer_id, i.invoice_amount,
SUM(pa.applied_amount) AS total_applied,
SUM(pa.applied_amount) - i.invoice_amount AS overpaid_amount,
COUNT(*) AS application_count,
    
GROUP_CONCAT(
DISTINCT pa.payment_id
ORDER BY pa.payment_id ) AS payment_ids
FROM invoices i
JOIN payment_applications pa ON i.invoice_id = pa.invoice_id
GROUP BY i.invoice_id, i.customer_id, i.invoice_amount
HAVING SUM(pa.applied_amount) > i.invoice_amount
ORDER BY overpaid_amount DESC
LIMIT 6;
#FINDINGS- Examined the largest overpayment cases individually.


----------------------------------------------------------------------------------------------
# Investigation 17 – Check whether payment allocations exceed invoice values:
SELECT i.invoice_id, i.customer_id, i.invoice_amount,
pa.payment_id, pa.applied_amount,
pa.applied_amount - i.invoice_amount AS invoice_overpayment, p.payment_amount,

CASE
WHEN pa.applied_amount > i.invoice_amount THEN 'APPLICATION EXCEEDS INVOICE' ELSE 'OK'
END AS allocation_status
FROM invoices i
JOIN payment_applications pa ON i.invoice_id = pa.invoice_id
JOIN payments p ON pa.payment_id = p.payment_id

WHERE pa.invoice_id IN ( SELECT invoice_id
FROM (SELECT i2.invoice_id
FROM invoices i2
JOIN payment_applications pa2 ON i2.invoice_id = pa2.invoice_id
GROUP BY i2.invoice_id, i2.invoice_amount
HAVING SUM(pa2.applied_amount) > i2.invoice_amount
) AS overpaid
)
ORDER BY invoice_overpayment DESC;
#FINDINGS- Confirmed all 179 exceptions have applied amounts exceeding their invoice amounts.


----------------------------------------------------------------------------------------------
# Investigation 18 – Payment allocation distribution:
SELECT invoice_count,
COUNT(*) AS payment_count,
SUM(payment_amount) AS total_payment_amount,
SUM(total_applied) AS total_applied_amount

FROM (SELECT p.payment_id, p.payment_amount,
COUNT(DISTINCT pa.invoice_id) AS invoice_count,
COALESCE(SUM(pa.applied_amount), 0) AS total_applied
FROM payments p
LEFT JOIN payment_applications pa ON p.payment_id = pa.payment_id
GROUP BY p.payment_id, p.payment_amount) AS payment_distribution
GROUP BY invoice_count
ORDER BY invoice_count;
#FINDINGS- Categorized 19,314 payments by the number of distinct invoices they funded.


----------------------------------------------------------------------------------------------
-- Establish the final exception dataset --
SELECT
i.invoice_id, i.customer_id, i.invoice_amount,
SUM(pa.applied_amount) AS total_applied,
SUM(pa.applied_amount) - i.invoice_amount AS overpayment_amount,
COUNT(*) AS application_count,
COUNT(DISTINCT pa.payment_id) AS payment_count,
CASE
WHEN SUM(pa.applied_amount) - i.invoice_amount >= 10000 THEN 'High'
WHEN SUM(pa.applied_amount) - i.invoice_amount >= 1000 THEN 'Medium' 
ELSE 'Low'
END AS exception_severity
FROM invoices i
JOIN payment_applications pa ON i.invoice_id = pa.invoice_id
GROUP BY i.invoice_id, i.customer_id, i.invoice_amount
HAVING SUM(pa.applied_amount) > i.invoice_amount
ORDER BY overpayment_amount DESC;



---------------------------------------------------------------------------------------------------
DESCRIBE fli_financial_adjustments;

DESCRIBE fli_sales_invoices;

# Inspect sample records:
SELECT * FROM fli_financial_adjustments
LIMIT 10;

SELECT * FROM fli_sales_invoices
LIMIT 10;

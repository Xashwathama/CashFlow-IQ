
from kpi_common import *

OUT = make_output("powerbi_exports")

# AR fact: invoice snapshot, one row per invoice.
ar = load_view("v_ar_snapshot_20260630")

ar_fact = ar[
    [
        "invoice_id", "customer_id", "customer_name", "segment",
        "invoice_date", "due_date", "invoice_amount", "applied_amount",
        "outstanding_balance", "payment_status", "aging_bucket",
        "days_past_due"
    ]
].copy()

ar_fact["as_of_date"] = AS_OF_DATE.date()
ar_fact["positive_receivable"] = money(
    ar_fact["outstanding_balance"]
).clip(lower=0)
ar_fact["negative_balance"] = money(
    ar_fact["outstanding_balance"]
).clip(upper=0)
ar_fact["is_overdue"] = (
    (ar_fact["positive_receivable"] > 0) &
    (money(ar_fact["days_past_due"]) > 0)
)

# AP fact: one row per AP supplementary record.
ap = load_view("v_ap_supplementary_clean")

ap_fact = ap[
    [
        "apid", "vendor", "invoice_date", "due_date",
        "amount", "currency", "payment_status", "paid_date",
        "terms", "payment_date_check"
    ]
].copy()

ap_fact["as_of_date"] = AS_OF_DATE.date()
ap_fact["due_date_parsed"] = parse_date(ap_fact["due_date"])
ap_fact["status_normalized"] = (
    ap_fact["payment_status"].astype(str).str.upper().str.strip()
)
ap_fact["days_past_due"] = (
    AS_OF_DATE - ap_fact["due_date_parsed"]
).dt.days.clip(lower=0)

ap_fact["open_gross_overdue_amount"] = np.where(
    (ap_fact["status_normalized"] == "OPEN") &
    (ap_fact["due_date_parsed"] < AS_OF_DATE),
    money(ap_fact["amount"]),
    0
)

ap_fact["partial_gross_bill_amount"] = np.where(
    (ap_fact["status_normalized"] == "PARTIAL") &
    (ap_fact["due_date_parsed"] < AS_OF_DATE),
    money(ap_fact["amount"]),
    0
)

# Customer dimension from AR snapshot.
dim_customer = (
    ar_fact[
        ["customer_id", "customer_name", "segment"]
    ]
    .drop_duplicates()
    .sort_values("customer_id")
)

# Vendor dimension from AP detail.
dim_vendor = (
    ap_fact[["vendor"]]
    .drop_duplicates()
    .sort_values("vendor")
)

# Bank fact is raw transaction detail with diagnostics, not cash flow.
bank = load_view("v_fli_bank_statement_clean")
bank_fact = bank.copy()
bank_fact["transaction_date"] = parse_date(
    bank_fact["transaction_date"]
)

# Adjustment fact remains separate from bank movement.
adjustments = load_view("v_fli_adjustment_clean")
adjustment_fact = adjustments.copy()
adjustment_fact["adjustment_date"] = parse_date(
    adjustment_fact["adjustment_date"]
)

# Payment linkage fact: one row per payment, no duplicated allocation.
payments = load_view("v_fli_payment_clean")
payment_fact = payments.copy()
payment_fact["payment_date"] = parse_date(payment_fact["payment_date"])
payment_fact["linkage_pattern"] = np.select(
    [
        payment_fact["invoice_id"].notna() &
        payment_fact["bill_id"].notna(),
        payment_fact["invoice_id"].notna() &
        payment_fact["bill_id"].isna(),
        payment_fact["invoice_id"].isna() &
        payment_fact["bill_id"].notna()
    ],
    ["BOTH_LINKED", "INVOICE_ONLY", "BILL_ONLY"],
    default="UNASSIGNED"
)
payment_fact["allocation_status"] = np.where(
    payment_fact["linkage_pattern"] == "BOTH_LINKED",
    "NOT_ALLOCATED_DUAL_LINK",
    "NOT_ALLOCATED"
)

# Date dimension spanning known date columns in supported fact tables.
date_values = []

for frame, columns in [
    (ar_fact, ["invoice_date", "due_date"]),
    (ap_fact, ["invoice_date", "due_date", "paid_date"]),
    (bank_fact, ["transaction_date"]),
    (adjustment_fact, ["adjustment_date"]),
    (payment_fact, ["payment_date"])
]:
    for col in columns:
        parsed = parse_date(frame[col])
        date_values.extend(parsed.dropna().dt.normalize().tolist())

if date_values:
    dates = pd.date_range(
        min(date_values).normalize(),
        max(date_values).normalize(),
        freq="D"
    )
    dim_date = pd.DataFrame({"date": dates})
    dim_date["year"] = dim_date["date"].dt.year
    dim_date["quarter"] = dim_date["date"].dt.quarter
    dim_date["month_number"] = dim_date["date"].dt.month
    dim_date["month_name"] = dim_date["date"].dt.month_name()
    dim_date["year_month"] = dim_date["date"].dt.to_period("M").astype(str)
    dim_date["day"] = dim_date["date"].dt.day
else:
    dim_date = pd.DataFrame(
        columns=[
            "date", "year", "quarter", "month_number",
            "month_name", "year_month", "day"
        ]
    )

save(ar_fact, OUT, "fact_ar_invoice_snapshot.csv")
save(ap_fact, OUT, "fact_ap_bill.csv")
save(bank_fact, OUT, "fact_bank_transaction_diagnostics.csv")
save(adjustment_fact, OUT, "fact_financial_adjustment.csv")
save(payment_fact, OUT, "fact_payment_linkage.csv")
save(dim_customer, OUT, "dim_customer.csv")
save(dim_vendor, OUT, "dim_vendor.csv")
save(dim_date, OUT, "dim_date.csv")

print("\nPower BI export preparation complete.")
print("AR and AP facts remain separate.")
print("Bank transactions are not labeled operating cash flow.")

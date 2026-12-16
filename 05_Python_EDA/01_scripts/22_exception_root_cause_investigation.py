
from kpi_common import *

OUT = make_output("exception_investigation")

# ---------------------------------------------------------
# 1. BANK SIGN EXCEPTION BREAKDOWN
# ---------------------------------------------------------

bank = load_view("v_fli_bank_statement_clean")

require_columns(
    bank,
    [
        "transaction_id", "account_id", "account_name",
        "account_type", "currency", "transaction_date",
        "transaction_type", "raw_transaction_amount",
        "balance_after_transaction", "sign_check"
    ],
    "v_fli_bank_statement_clean"
)

bank["raw_transaction_amount"] = money(
    bank["raw_transaction_amount"]
)

bank["sign_check_normalized"] = (
    bank["sign_check"].astype(str).str.upper().str.strip()
)

bank_status = (
    bank.groupby(
        ["sign_check_normalized", "transaction_type", "currency"],
        dropna=False
    )
    .agg(
        transaction_count=("transaction_id", "nunique"),
        raw_amount_total=("raw_transaction_amount", "sum"),
        negative_amount_count=(
            "raw_transaction_amount", lambda x: (x < 0).sum()
        ),
        positive_amount_count=(
            "raw_transaction_amount", lambda x: (x > 0).sum()
        )
    )
    .reset_index()
)

bank_exceptions = bank[
    bank["sign_check_normalized"].str.contains(
        "INCONSISTENT|REVIEW", na=False
    )
].copy()

# ---------------------------------------------------------
# 2. NEGATIVE AR BALANCE INVESTIGATION
# ---------------------------------------------------------

ar = load_view("v_ar_snapshot_20260630")

require_columns(
    ar,
    [
        "invoice_id", "customer_id", "customer_name", "segment",
        "invoice_date", "due_date", "invoice_amount",
        "applied_amount", "outstanding_balance",
        "application_count", "payment_status",
        "aging_bucket", "days_past_due"
    ],
    "v_ar_snapshot_20260630"
)

for col in [
    "invoice_amount", "applied_amount",
    "outstanding_balance", "days_past_due",
    "application_count"
]:
    ar[col] = money(ar[col])

negative_ar = ar[ar["outstanding_balance"] < 0].copy()

negative_ar["applied_minus_invoice"] = (
    negative_ar["applied_amount"] -
    negative_ar["invoice_amount"]
)

negative_ar["negative_balance_magnitude"] = (
    negative_ar["outstanding_balance"].abs()
)

negative_ar["application_relationship"] = np.select(
    [
        negative_ar["applied_amount"] >
        negative_ar["invoice_amount"] + 0.01,

        negative_ar["applied_amount"] <
        negative_ar["invoice_amount"] - 0.01,

        (
            negative_ar["applied_amount"] -
            negative_ar["invoice_amount"]
        ).abs() <= 0.01
    ],
    [
        "APPLIED_EXCEEDS_INVOICE",
        "APPLIED_BELOW_INVOICE",
        "APPLIED_EQUALS_INVOICE"
    ],
    default="REVIEW"
)

negative_ar_summary = (
    negative_ar.groupby(
        ["payment_status", "aging_bucket", "application_relationship"],
        dropna=False
    )
    .agg(
        invoice_count=("invoice_id", "nunique"),
        negative_balance_total=("outstanding_balance", "sum"),
        negative_balance_magnitude=(
            "negative_balance_magnitude", "sum"
        ),
        average_application_count=("application_count", "mean")
    )
    .reset_index()
)

# ---------------------------------------------------------
# 3. NEGATIVE ADJUSTMENT INVESTIGATION
# ---------------------------------------------------------

adjustments = load_view("v_fli_adjustment_clean")

require_columns(
    adjustments,
    [
        "adjustment_id", "account_id", "account_name",
        "account_type", "currency", "adjustment_date",
        "adjustment_amount", "adjustment_reason", "amount_sign"
    ],
    "v_fli_adjustment_clean"
)

adjustments["adjustment_amount"] = money(
    adjustments["adjustment_amount"]
)

negative_adjustments = adjustments[
    adjustments["adjustment_amount"] < 0
].copy()

adjustment_reason_summary = (
    negative_adjustments.groupby(
        ["account_type", "currency", "adjustment_reason"],
        dropna=False
    )
    .agg(
        adjustment_count=("adjustment_id", "nunique"),
        negative_amount_total=("adjustment_amount", "sum"),
        average_negative_amount=("adjustment_amount", "mean")
    )
    .reset_index()
    .sort_values("negative_amount_total")
)

adjustment_account_summary = (
    negative_adjustments.groupby(
        ["account_id", "account_name", "account_type", "currency"],
        dropna=False
    )
    .agg(
        adjustment_count=("adjustment_id", "nunique"),
        negative_adjustment_total=("adjustment_amount", "sum")
    )
    .reset_index()
)

# ---------------------------------------------------------
# 4. PAYMENT LINKAGE AND REFERENCE VALIDATION
# ---------------------------------------------------------

payments = load_view("v_fli_payment_clean")
sales = load_view("v_fli_sales_invoice_clean")
bills = load_view("v_fli_vendor_bill_clean")

require_columns(
    payments,
    [
        "payment_id", "invoice_id", "bill_id", "amount",
        "payment_date", "transaction_fee",
        "invoice_account_id", "invoice_currency",
        "bill_account_id", "bill_currency",
        "payment_reference_type", "account_match_check"
    ],
    "v_fli_payment_clean"
)

require_columns(
    sales,
    ["invoice_id", "account_id", "currency", "total_amount"],
    "v_fli_sales_invoice_clean"
)

require_columns(
    bills,
    ["bill_id", "account_id", "currency", "amount_due"],
    "v_fli_vendor_bill_clean"
)

payments["amount"] = money(payments["amount"])
payments["transaction_fee"] = money(payments["transaction_fee"])

payments["has_invoice_link"] = payments["invoice_id"].notna()
payments["has_bill_link"] = payments["bill_id"].notna()

payments["linkage_pattern"] = np.select(
    [
        payments["has_invoice_link"] & payments["has_bill_link"],
        payments["has_invoice_link"] & ~payments["has_bill_link"],
        ~payments["has_invoice_link"] & payments["has_bill_link"]
    ],
    ["BOTH_LINKED", "INVOICE_ONLY", "BILL_ONLY"],
    default="UNASSIGNED"
)

# Compare each supplied invoice reference with the real invoice table.
invoice_lookup = sales[
    ["invoice_id", "account_id", "currency", "total_amount"]
].rename(columns={
    "account_id": "actual_invoice_account_id",
    "currency": "actual_invoice_currency",
    "total_amount": "linked_invoice_total"
})

payments = payments.merge(
    invoice_lookup,
    on="invoice_id",
    how="left",
    indicator="invoice_reference_merge"
)

payments["invoice_reference_exists"] = np.where(
    payments["invoice_id"].isna(),
    pd.NA,
    payments["invoice_reference_merge"].eq("both")
)

payments["invoice_account_reconciliation"] = np.where(
    payments["invoice_id"].isna(),
    "NO_INVOICE_LINK",
    np.where(
        payments["invoice_account_id"].eq(
            payments["actual_invoice_account_id"]
        ),
        "MATCH",
        "REVIEW"
    )
)

payments["invoice_currency_reconciliation"] = np.where(
    payments["invoice_id"].isna(),
    "NO_INVOICE_LINK",
    np.where(
        payments["invoice_currency"].eq(
            payments["actual_invoice_currency"]
        ),
        "MATCH",
        "REVIEW"
    )
)

# Compare each supplied bill reference with the real bill table.
bill_lookup = bills[
    ["bill_id", "account_id", "currency", "amount_due"]
].rename(columns={
    "account_id": "actual_bill_account_id",
    "currency": "actual_bill_currency",
    "amount_due": "linked_bill_amount"
})

payments = payments.merge(
    bill_lookup,
    on="bill_id",
    how="left",
    indicator="bill_reference_merge"
)

payments["bill_reference_exists"] = np.where(
    payments["bill_id"].isna(),
    pd.NA,
    payments["bill_reference_merge"].eq("both")
)

payments["bill_account_reconciliation"] = np.where(
    payments["bill_id"].isna(),
    "NO_BILL_LINK",
    np.where(
        payments["bill_account_id"].eq(
            payments["actual_bill_account_id"]
        ),
        "MATCH",
        "REVIEW"
    )
)

payments["bill_currency_reconciliation"] = np.where(
    payments["bill_id"].isna(),
    "NO_BILL_LINK",
    np.where(
        payments["bill_currency"].eq(
            payments["actual_bill_currency"]
        ),
        "MATCH",
        "REVIEW"
    )
)

payments["invoice_reference_missing"] = (
    payments["invoice_id"].notna() &
    payments["invoice_reference_merge"].ne("both")
)

payments["bill_reference_missing"] = (
    payments["bill_id"].notna() &
    payments["bill_reference_merge"].ne("both")
)

# These are exception flags, not proof of invalid transactions.
payment_exceptions = payments[
    (payments["linkage_pattern"] == "UNASSIGNED") |
    payments["invoice_reference_missing"] |
    payments["bill_reference_missing"] |
    (payments["invoice_account_reconciliation"] == "REVIEW") |
    (payments["bill_account_reconciliation"] == "REVIEW") |
    (payments["invoice_currency_reconciliation"] == "REVIEW") |
    (payments["bill_currency_reconciliation"] == "REVIEW")
].copy()

payment_summary = (
    payments.groupby("linkage_pattern", dropna=False)
    .agg(
        payment_count=("payment_id", "nunique"),
        payment_amount_total=("amount", "sum"),
        transaction_fee_total=("transaction_fee", "sum"),
        missing_invoice_reference_count=(
            "invoice_reference_missing", "sum"
        ),
        missing_bill_reference_count=(
            "bill_reference_missing", "sum"
        )
    )
    .reset_index()
)

# ---------------------------------------------------------
# 5. CONSOLIDATED EXCEPTION REGISTER
# ---------------------------------------------------------

register = []

for _, row in bank_status.iterrows():
    if "INCONSISTENT" in row["sign_check_normalized"] or \
       "REVIEW" in row["sign_check_normalized"]:
        register.append({
            "domain": "BANK",
            "exception": row["sign_check_normalized"],
            "subgroup": f"{row['transaction_type']} / {row['currency']}",
            "record_count": row["transaction_count"],
            "amount": row["raw_amount_total"],
            "interpretation": "Requires sign or transfer rule confirmation"
        })

for _, row in negative_ar_summary.iterrows():
    register.append({
        "domain": "AR",
        "exception": "NEGATIVE_OUTSTANDING",
        "subgroup": (
            f"{row['payment_status']} / {row['aging_bucket']} / "
            f"{row['application_relationship']}"
        ),
        "record_count": row["invoice_count"],
        "amount": row["negative_balance_total"],
        "interpretation": "Review credits, overpayments, or application logic"
    })

for _, row in adjustment_account_summary.iterrows():
    register.append({
        "domain": "ADJUSTMENTS",
        "exception": "NEGATIVE_ADJUSTMENT",
        "subgroup": (
            f"{row['account_type']} / {row['currency']} / "
            f"Account {row['account_id']}"
        ),
        "record_count": row["adjustment_count"],
        "amount": row["negative_adjustment_total"],
        "interpretation": "Business sign convention not confirmed"
    })

for _, row in payment_summary.iterrows():
    if row["linkage_pattern"] in ["BOTH_LINKED", "UNASSIGNED"]:
        register.append({
            "domain": "PAYMENTS",
            "exception": row["linkage_pattern"],
            "subgroup": "Payment linkage",
            "record_count": row["payment_count"],
            "amount": row["payment_amount_total"],
            "interpretation": "Do not allocate twice or infer missing link"
        })

register_df = pd.DataFrame(register)

# ---------------------------------------------------------
# 6. EXPORT
# ---------------------------------------------------------

save(bank_status, OUT, "bank_sign_check_breakdown.csv")
save(bank_exceptions, OUT, "bank_sign_exception_detail.csv")

save(negative_ar, OUT, "negative_ar_invoice_detail.csv")
save(negative_ar_summary, OUT, "negative_ar_root_cause_summary.csv")

save(negative_adjustments, OUT, "negative_adjustment_detail.csv")
save(adjustment_reason_summary, OUT, "negative_adjustment_reason_summary.csv")
save(adjustment_account_summary, OUT, "negative_adjustment_account_summary.csv")

save(payments, OUT, "payment_reference_validation.csv")
save(payment_exceptions, OUT, "payment_reference_exceptions.csv")
save(payment_summary, OUT, "payment_linkage_root_cause_summary.csv")

save(register_df, OUT, "consolidated_exception_root_cause_register.csv")

print("\nPhase 5.2 exception investigation completed.")
print(f"Bank sign categories: {len(bank_status)}")
print(f"Negative AR invoices: {len(negative_ar)}")
print(f"Negative adjustments: {len(negative_adjustments)}")
print(f"Payment exception rows: {len(payment_exceptions)}")
print(f"Consolidated exception groups: {len(register_df)}")

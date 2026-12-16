
from kpi_common import *

OUT = make_output("cash_ledger")

bank = load_view("v_fli_bank_statement_clean")
adjustments = load_view("v_fli_adjustment_clean")
payments = load_view("v_fli_payment_clean")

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

require_columns(
    adjustments,
    [
        "adjustment_id", "account_id", "currency",
        "adjustment_date", "adjustment_amount", "amount_sign"
    ],
    "v_fli_adjustment_clean"
)

require_columns(
    payments,
    [
        "payment_id", "invoice_id", "bill_id", "amount",
        "payment_date", "transaction_fee", "invoice_currency",
        "bill_currency", "account_match_check",
        "payment_reference_type"
    ],
    "v_fli_payment_clean"
)

# BANK MOVEMENT DIAGNOSTICS
bank = bank.copy()
bank["transaction_date_parsed"] = parse_date(bank["transaction_date"])
bank["raw_transaction_amount"] = money(bank["raw_transaction_amount"])
bank["balance_after_transaction"] = money(
    bank["balance_after_transaction"]
)

bank["sign_review_flag"] = (
    bank["sign_check"].astype(str).str.upper().str.contains(
        "INCONSISTENT|REVIEW", regex=True
    )
)

bank_summary = (
    bank.groupby(
        ["currency", "account_id", "account_name", "transaction_type"],
        dropna=False
    )
    .agg(
        transaction_count=("transaction_id", "nunique"),
        raw_signed_amount_total=("raw_transaction_amount", "sum"),
        raw_amount_average=("raw_transaction_amount", "mean"),
        sign_review_count=("sign_review_flag", "sum")
    )
    .reset_index()
)

bank_monthly = bank.dropna(subset=["transaction_date_parsed"]).copy()
bank_monthly["transaction_month"] = (
    bank_monthly["transaction_date_parsed"].dt.to_period("M").astype(str)
)

bank_monthly_summary = (
    bank_monthly.groupby(
        ["currency", "transaction_month", "transaction_type"],
        dropna=False
    )
    .agg(
        transaction_count=("transaction_id", "nunique"),
        raw_signed_amount_total=("raw_transaction_amount", "sum"),
        sign_review_count=("sign_review_flag", "sum")
    )
    .reset_index()
)

# Consecutive balance movement diagnostic.
bank_ordered = bank.sort_values(
    ["currency", "account_id", "transaction_date_parsed", "transaction_id"]
).copy()

bank_ordered["previous_recorded_balance"] = (
    bank_ordered.groupby(["currency", "account_id"])[
        "balance_after_transaction"
    ].shift(1)
)

bank_ordered["recorded_balance_change"] = (
    bank_ordered["balance_after_transaction"] -
    bank_ordered["previous_recorded_balance"]
)

bank_ordered["balance_change_minus_raw_amount"] = (
    bank_ordered["recorded_balance_change"] -
    bank_ordered["raw_transaction_amount"]
)

bank_ordered["balance_movement_check"] = np.where(
    bank_ordered["previous_recorded_balance"].isna(),
    "FIRST_OBSERVATION_NO_OPENING_BALANCE",
    np.where(
        bank_ordered["balance_change_minus_raw_amount"].abs() <= 0.01,
        "MATCH",
        "REVIEW_SIGN_OR_BALANCE_LOGIC"
    )
)

# ADJUSTMENT DIAGNOSTICS
adjustments = adjustments.copy()
adjustments["adjustment_date_parsed"] = parse_date(
    adjustments["adjustment_date"]
)
adjustments["adjustment_amount"] = money(
    adjustments["adjustment_amount"]
)

adjustment_summary = (
    adjustments.groupby(["currency", "account_id"], dropna=False)
    .agg(
        adjustment_count=("adjustment_id", "nunique"),
        raw_adjustment_total=("adjustment_amount", "sum"),
        positive_adjustment_count=("adjustment_amount", lambda x: (x > 0).sum()),
        negative_adjustment_count=("adjustment_amount", lambda x: (x < 0).sum())
    )
    .reset_index()
)

adjustment_monthly = adjustments.dropna(
    subset=["adjustment_date_parsed"]
).copy()
adjustment_monthly["adjustment_month"] = (
    adjustment_monthly["adjustment_date_parsed"]
    .dt.to_period("M").astype(str)
)

adjustment_monthly_summary = (
    adjustment_monthly.groupby(
        ["currency", "adjustment_month"], dropna=False
    )
    .agg(
        adjustment_count=("adjustment_id", "nunique"),
        raw_adjustment_total=("adjustment_amount", "sum"),
        negative_adjustment_count=(
            "adjustment_amount", lambda x: (x < 0).sum()
        ),
        positive_adjustment_count=(
            "adjustment_amount", lambda x: (x > 0).sum()
        )
    )
    .reset_index()
)

# PAYMENT LINKAGE: NEVER ALLOCATE A DUAL-LINKED PAYMENT TWICE.
payments = payments.copy()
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

payments["invoice_bill_currency_match"] = np.where(
    payments["has_invoice_link"] & payments["has_bill_link"],
    payments["invoice_currency"].eq(payments["bill_currency"]),
    pd.NA
)

payments["payment_amount"] = money(payments["amount"])
payments["payment_date_parsed"] = parse_date(payments["payment_date"])

linkage_summary = (
    payments.groupby("linkage_pattern", dropna=False)
    .agg(
        payment_count=("payment_id", "nunique"),
        raw_payment_amount=("payment_amount", "sum"),
        transaction_fees=("transaction_fee", "sum")
    )
    .reset_index()
)

currency_mismatch = payments[
    (payments["linkage_pattern"] == "BOTH_LINKED") &
    (payments["invoice_currency"] != payments["bill_currency"])
].copy()

account_mismatch = payments[
    payments["account_match_check"].astype(str).str.upper()
    .str.contains("DIFFERENT", na=False)
].copy()

# Payment amount is not assigned to both linked documents.
payments["allocation_status"] = np.where(
    payments["linkage_pattern"] == "BOTH_LINKED",
    "NOT_ALLOCATED_DUAL_LINK",
    np.where(
        payments["linkage_pattern"] == "UNASSIGNED",
        "UNASSIGNED_PAYMENT",
        "SINGLE_LINK_PRESENT_NOT_RECONCILED"
    )
)

save(bank, OUT, "bank_transaction_detail.csv")
save(bank_summary, OUT, "bank_movement_by_account_currency_type.csv")
save(bank_monthly_summary, OUT, "bank_monthly_movement_by_currency.csv")
save(bank_ordered, OUT, "bank_balance_movement_diagnostics.csv")
save(adjustments, OUT, "adjustment_detail.csv")
save(adjustment_summary, OUT, "adjustment_by_account_currency.csv")
save(adjustment_monthly_summary, OUT, "adjustment_monthly_by_currency.csv")
save(payments, OUT, "payment_linkage_detail.csv")
save(linkage_summary, OUT, "payment_linkage_summary.csv")
save(currency_mismatch, OUT, "dual_link_currency_mismatches.csv")
save(account_mismatch, OUT, "payment_account_mismatches.csv")

print("\nLedger diagnostics complete.")
print("No operating cash flow or payment allocation has been inferred.")

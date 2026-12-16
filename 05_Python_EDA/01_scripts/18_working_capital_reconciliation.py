
from kpi_common import *

OUT = make_output("reconciliation")

results = []
blocked = []

def add_result(domain, test, source, comparison, difference, status, note):
    results.append({
        "domain": domain,
        "test": test,
        "source_value": source,
        "comparison_value": comparison,
        "difference": difference,
        "status": status,
        "note": note
    })

# 1. AR SNAPSHOT VS AR AGING SUMMARY
ar = load_view("v_ar_snapshot_20260630")
ar_summary = load_view("v_ar_aging_summary")

require_columns(
    ar,
    ["invoice_id", "outstanding_balance", "aging_bucket"],
    "v_ar_snapshot_20260630"
)
require_columns(
    ar_summary,
    ["aging_bucket", "invoice_count", "outstanding_amount"],
    "v_ar_aging_summary"
)

ar["outstanding_balance"] = money(ar["outstanding_balance"])

# Positive balances only: the summary may exclude zero/negative balances.
ar_positive = ar[ar["outstanding_balance"] > 0]

ar_group = (
    ar_positive.groupby("aging_bucket")
    .agg(
        source_invoice_count=("invoice_id", "nunique"),
        source_amount=("outstanding_balance", "sum")
    )
    .reset_index()
)

ar_compare = ar_group.merge(
    ar_summary[["aging_bucket", "invoice_count", "outstanding_amount"]],
    on="aging_bucket",
    how="outer",
    indicator=True
)

for _, row in ar_compare.iterrows():
    amount_diff = row["source_amount"] - row["outstanding_amount"]
    count_diff = row["source_invoice_count"] - row["invoice_count"]

    matched = (
        row["_merge"] == "both" and
        abs(amount_diff) <= 0.01 and
        count_diff == 0
    )

    add_result(
        "AR",
        f"Snapshot vs aging bucket: {row['aging_bucket']}",
        row["source_amount"],
        row["outstanding_amount"],
        amount_diff,
        "MATCH" if matched else "REVIEW",
        f"Invoice count difference: {count_diff}; positive balances only"
    )

# 2. AP DETAIL VS VENDOR SUMMARY
ap = load_view("v_ap_supplementary_clean")
ap_summary = load_view("v_ap_vendor_summary")

ap_detail = (
    ap.groupby(["vendor", "currency"], dropna=False)
    .agg(
        source_bill_count=("apid", "nunique"),
        source_billed=("amount", "sum")
    )
    .reset_index()
)

ap_compare = ap_detail.merge(
    ap_summary[
        ["vendor", "currency", "bill_count", "total_billed"]
    ],
    on=["vendor", "currency"],
    how="outer",
    indicator=True
)

for _, row in ap_compare.iterrows():
    amount_diff = row["source_billed"] - row["total_billed"]
    count_diff = row["source_bill_count"] - row["bill_count"]

    matched = (
        row["_merge"] == "both" and
        abs(amount_diff) <= 0.01 and
        count_diff == 0
    )

    add_result(
        "AP",
        f"Vendor summary: {row['vendor']} / {row['currency']}",
        row["source_billed"],
        row["total_billed"],
        amount_diff,
        "MATCH" if matched else "REVIEW",
        f"Bill count difference: {count_diff}; currency kept separate"
    )

# 3. FLI BANK MONTHLY SUMMARY
# Monthly summary has no currency field. Cannot compare safely with
# row-level data grouped by currency.
blocked.append({
    "domain": "BANK",
    "test": "Monthly bank summary vs row-level transactions",
    "status": "BLOCKED",
    "reason": "Monthly summary has no currency dimension."
})

# 4. FLI ADJUSTMENT MONTHLY SUMMARY
blocked.append({
    "domain": "ADJUSTMENTS",
    "test": "Monthly adjustment summary vs row-level adjustments",
    "status": "BLOCKED",
    "reason": "Monthly summary has no currency dimension."
})

# 5. FLI PAYMENT MONTHLY SUMMARY
blocked.append({
    "domain": "PAYMENTS",
    "test": "Monthly payment summary vs row-level payments",
    "status": "BLOCKED",
    "reason": (
        "Row-level payments can be dual-linked and have separate invoice/bill "
        "currencies; monthly summary lacks a currency dimension."
    )
})

# 6. AR/AP CROSS-DOMAIN RECONCILIATION
blocked.append({
    "domain": "AR/AP",
    "test": "Cross-domain net working capital",
    "status": "BLOCKED",
    "reason": (
        "AR snapshot has no currency field and AP is multi-currency. "
        "A common currency basis is not established."
    )
})

result_df = pd.DataFrame(results)
blocked_df = pd.DataFrame(blocked)

save(result_df, OUT, "working_capital_reconciliation_results.csv")
save(blocked_df, OUT, "blocked_reconciliation_register.csv")
save(ar_compare, OUT, "ar_snapshot_aging_reconciliation_detail.csv")
save(ap_compare, OUT, "ap_vendor_reconciliation_detail.csv")

print("\nReconciliation summary:")
if not result_df.empty:
    print(result_df["status"].value_counts(dropna=False))
print(f"Blocked tests: {len(blocked_df)}")

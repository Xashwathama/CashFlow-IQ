
from kpi_common import *

OUT = make_output("ar")

snapshot = load_view("v_ar_snapshot_20260630")
aging_source = load_view("v_ar_aging_summary")
customer_source = load_view("v_ar_customer_summary")

require_columns(
    snapshot,
    [
        "invoice_id", "customer_id", "customer_name", "segment",
        "invoice_date", "due_date", "invoice_amount", "applied_amount",
        "outstanding_balance", "payment_status", "aging_bucket",
        "days_past_due"
    ],
    "v_ar_snapshot_20260630"
)

df = snapshot.copy()
df["invoice_amount"] = money(df["invoice_amount"])
df["applied_amount"] = money(df["applied_amount"])
df["outstanding_balance"] = money(df["outstanding_balance"])
df["days_past_due"] = money(df["days_past_due"])

# Invoice-level arithmetic diagnostic. It does not overwrite source balance.
df["calculated_balance"] = df["invoice_amount"] - df["applied_amount"]
df["balance_difference"] = (
    df["calculated_balance"] - df["outstanding_balance"]
)
df["balance_reconciliation_status"] = np.where(
    df["balance_difference"].abs() <= 0.01,
    "MATCH",
    "REVIEW"
)

# Separate receivables from negative balances.
df["positive_receivable"] = df["outstanding_balance"].clip(lower=0)
df["negative_balance"] = df["outstanding_balance"].clip(upper=0)
df["is_overdue_positive_receivable"] = (
    (df["positive_receivable"] > 0) &
    (df["days_past_due"] > 0)
)

# Aging output: do not count zero-balance invoices as receivables.
positive = df[df["positive_receivable"] > 0].copy()

aging = (
    positive.groupby("aging_bucket", dropna=False)
    .agg(
        invoice_count=("invoice_id", "nunique"),
        positive_receivable=("positive_receivable", "sum"),
        overdue_invoice_count=("is_overdue_positive_receivable", "sum"),
        average_days_past_due=("days_past_due", "mean")
    )
    .reset_index()
)

aging["as_of_date"] = AS_OF_DATE.date()
aging["currency_status"] = "NOT_AVAILABLE_IN_AR_SNAPSHOT"

# Overdue exposure based on positive outstanding and positive days past due.
overdue = positive[positive["is_overdue_positive_receivable"]].copy()

overdue_summary = (
    overdue.groupby(["segment"], dropna=False)
    .agg(
        overdue_invoice_count=("invoice_id", "nunique"),
        overdue_receivable=("positive_receivable", "sum"),
        customer_count=("customer_id", "nunique")
    )
    .reset_index()
)

overdue_summary["as_of_date"] = AS_OF_DATE.date()
overdue_summary["currency_status"] = "NOT_AVAILABLE_IN_AR_SNAPSHOT"

# Customer concentration: keep negative balances separate.
customer = (
    df.groupby(["customer_id", "customer_name", "segment"], dropna=False)
    .agg(
        invoice_count=("invoice_id", "nunique"),
        positive_receivable=("positive_receivable", "sum"),
        negative_balance=("negative_balance", "sum"),
        net_outstanding=("outstanding_balance", "sum")
    )
    .reset_index()
    .sort_values("positive_receivable", ascending=False)
)

total_positive = customer["positive_receivable"].sum()
customer["share_of_positive_receivables_pct"] = (
    customer["positive_receivable"] / total_positive * 100
    if total_positive > 0 else np.nan
)
customer["cumulative_share_pct"] = (
    customer["share_of_positive_receivables_pct"].cumsum()
)

# Reconcile invoice arithmetic.
recon = (
    df.groupby("balance_reconciliation_status", dropna=False)
    .agg(
        invoice_count=("invoice_id", "nunique"),
        absolute_difference=("balance_difference",
                             lambda x: x.abs().sum())
    )
    .reset_index()
)

# Reconcile snapshot buckets to the existing AR aging summary.
snapshot_bucket = (
    positive.groupby("aging_bucket")
    .agg(
        snapshot_invoice_count=("invoice_id", "nunique"),
        snapshot_outstanding=("positive_receivable", "sum")
    )
    .reset_index()
)

require_columns(
    aging_source,
    ["aging_bucket", "invoice_count", "outstanding_amount"],
    "v_ar_aging_summary"
)

aging_compare = snapshot_bucket.merge(
    aging_source[["aging_bucket", "invoice_count", "outstanding_amount"]],
    on="aging_bucket",
    how="outer",
    indicator=True
)
aging_compare["invoice_count_difference"] = (
    aging_compare["snapshot_invoice_count"] -
    aging_compare["invoice_count"]
)
aging_compare["amount_difference"] = (
    aging_compare["snapshot_outstanding"] -
    aging_compare["outstanding_amount"]
)
aging_compare["reconciliation_status"] = np.where(
    (aging_compare["amount_difference"].abs() <= 0.01) &
    (aging_compare["invoice_count_difference"] == 0) &
    (aging_compare["_merge"] == "both"),
    "MATCH",
    "REVIEW"
)

# Snapshot-level control totals.
control = pd.DataFrame([{
    "as_of_date": AS_OF_DATE.date(),
    "snapshot_rows": len(df),
    "unique_invoices": df["invoice_id"].nunique(),
    "positive_receivables": df["positive_receivable"].sum(),
    "negative_balances": df["negative_balance"].sum(),
    "net_outstanding": df["outstanding_balance"].sum(),
    "overdue_positive_receivables": overdue["positive_receivable"].sum(),
    "negative_balance_invoice_count": int(
        (df["outstanding_balance"] < 0).sum()
    ),
    "balance_reconciliation_failures": int(
        (df["balance_reconciliation_status"] != "MATCH").sum()
    ),
    "currency_available": False
}])

save(df, OUT, "ar_invoice_snapshot_detail.csv")
save(aging, OUT, "ar_aging_kpis.csv")
save(overdue_summary, OUT, "ar_overdue_summary.csv")
save(customer, OUT, "ar_customer_concentration.csv")
save(recon, OUT, "ar_balance_reconciliation.csv")
save(aging_compare, OUT, "ar_aging_summary_reconciliation.csv")
save(control, OUT, "ar_control_totals.csv")

print("\nAR engineering complete.")
print(control.to_string(index=False))
print("\nImportant: AR snapshot has no currency column.")

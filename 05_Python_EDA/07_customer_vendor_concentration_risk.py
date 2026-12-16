
import os
import getpass
import warnings

import numpy as np
import pandas as pd
import matplotlib.pyplot as plt
import seaborn as sns

from sqlalchemy import create_engine
from sqlalchemy.engine import URL

warnings.filterwarnings("ignore", category=FutureWarning)

# ==========================================================
# 1. CONFIGURATION
# ==========================================================

BASE_DIR = os.path.dirname(os.path.abspath(__file__))

OUTPUT_DIR = os.path.join(
    BASE_DIR,
    "04_outputs",
    "phase4",
    "concentration_risk"
)

CHART_DIR = os.path.join(OUTPUT_DIR, "charts")

os.makedirs(OUTPUT_DIR, exist_ok=True)
os.makedirs(CHART_DIR, exist_ok=True)

print("=" * 65)
print("CASHFLOW IQ - PHASE 4.4")
print("CUSTOMER & VENDOR CONCENTRATION AND WORKING CAPITAL RISK")
print("=" * 65)

# ==========================================================
# 2. DATABASE CONNECTION
# ==========================================================

password = getpass.getpass("Enter MySQL password: ")

url = URL.create(
    "mysql+pymysql",
    username="root",
    password=password,
    host="localhost",
    port=3306,
    database="cashflow_iq"
)

engine = create_engine(url)

# ==========================================================
# 3. LOAD REPORTING VIEWS
# ==========================================================

VIEW_NAMES = [
    "v_ar_customer_summary",
    "v_ar_aging_summary",
    "v_ar_invoice_clean",
    "v_ap_vendor_summary",
    "v_ap_supplementary_clean",
    "v_fli_account_summary",
    "v_fli_payment_clean"
]

data = {}

for view in VIEW_NAMES:
    try:
        df = pd.read_sql(f"SELECT * FROM `{view}`", engine)
        data[view] = df
        print(f"Loaded {view}: {df.shape}")
    except Exception as e:
        print(f"ERROR loading {view}: {e}")

engine.dispose()

# ==========================================================
# 4. HELPER FUNCTIONS
# ==========================================================

def save_csv(df, filename):
    path = os.path.join(OUTPUT_DIR, filename)
    df.to_csv(path, index=False)
    print(f"Saved: {filename}")


def require_columns(df, columns, dataset_name):
    missing = [c for c in columns if c not in df.columns]

    if missing:
        raise ValueError(
            f"{dataset_name} missing columns: {missing}"
        )


def concentration_analysis(
    df,
    group_cols,
    value_col,
    output_name
):
    """
    Calculate concentration separately for each group.
    For example, vendor concentration within each currency.
    """

    results = []

    for group_values, group in df.groupby(
        group_cols,
        dropna=False
    ):

        group = group.copy()

        group[value_col] = pd.to_numeric(
            group[value_col],
            errors="coerce"
        )

        group = group.dropna(subset=[value_col])

        # Concentration is meaningful for non-negative values.
        group = group[group[value_col] >= 0]

        if group.empty:
            continue

        grouped = (
            group.groupby(
                group_cols[-1] if len(group_cols) == 1
                else group_cols[0],
                dropna=False
            )[value_col]
            .sum()
            .reset_index()
        ) if len(group_cols) == 1 else group

        # The caller supplies pre-aggregated entity rows.
        # Keep entity rows separate and sort by value.
        entity_col = (
            "customer_name"
            if "customer_name" in group.columns
            else "vendor"
        )

        if entity_col not in group.columns:
            continue

        grouped = (
            group.groupby(entity_col, dropna=False)[value_col]
            .sum()
            .reset_index()
            .sort_values(value_col, ascending=False)
        )

        total = grouped[value_col].sum()

        if total <= 0:
            continue

        grouped["share_pct"] = (
            grouped[value_col] / total * 100
        )

        grouped["cumulative_share_pct"] = (
            grouped["share_pct"].cumsum()
        )

        grouped["rank"] = np.arange(1, len(grouped) + 1)

        grouped["population_total"] = total

        # HHI = sum of squared percentage shares.
        hhi = (grouped["share_pct"] ** 2).sum()

        grouped["concentration_hhi"] = hhi

        if isinstance(group_values, tuple):
            for col, value in zip(group_cols, group_values):
                grouped[col] = value
        else:
            grouped[group_cols[0]] = group_values

        results.append(grouped)

    if results:
        output = pd.concat(results, ignore_index=True)
        save_csv(output, output_name)
        return output

    return pd.DataFrame()


# ==========================================================
# 5. CUSTOMER CONCENTRATION
# ==========================================================

print("\nPHASE 4.4.1 - CUSTOMER CONCENTRATION")

customers = data["v_ar_customer_summary"].copy()

require_columns(
    customers,
    [
        "customer_id",
        "customer_name",
        "segment",
        "invoice_count",
        "total_invoiced",
        "total_applied",
        "positive_outstanding",
        "overpayment_amount",
        "unpaid_invoices",
        "partially_paid_invoices",
        "overpaid_invoices",
        "invoices_90_plus",
        "average_invoice_amount"
    ],
    "v_ar_customer_summary"
)

customer_numeric = [
    "invoice_count",
    "total_invoiced",
    "total_applied",
    "positive_outstanding",
    "overpayment_amount",
    "unpaid_invoices",
    "partially_paid_invoices",
    "overpaid_invoices",
    "invoices_90_plus",
    "average_invoice_amount"
]

for col in customer_numeric:
    customers[col] = pd.to_numeric(
        customers[col],
        errors="coerce"
    )

# Rank by invoiced amount.
customers = customers.sort_values(
    "total_invoiced",
    ascending=False
).reset_index(drop=True)

total_customer_invoiced = customers[
    "total_invoiced"
].sum()

customers["invoiced_share_pct"] = (
    customers["total_invoiced"]
    / total_customer_invoiced * 100
)

customers["invoiced_cumulative_share_pct"] = (
    customers["invoiced_share_pct"].cumsum()
)

customers["invoiced_rank"] = np.arange(
    1, len(customers) + 1
)

# Outstanding concentration.
total_outstanding = customers[
    "positive_outstanding"
].sum()

customers["outstanding_share_pct"] = (
    customers["positive_outstanding"]
    / total_outstanding * 100
    if total_outstanding > 0 else np.nan
)

customers["outstanding_rank"] = (
    customers["positive_outstanding"]
    .rank(method="dense", ascending=False)
)

# Risk flags are indicators, not final risk classifications.
customers["has_90_plus_invoices"] = (
    customers["invoices_90_plus"] > 0
)

customers["has_overpayment"] = (
    customers["overpayment_amount"] > 0
)

customers["has_unpaid_invoices"] = (
    customers["unpaid_invoices"] > 0
)

customers["has_partial_invoices"] = (
    customers["partially_paid_invoices"] > 0
)

customers["outstanding_to_invoiced_pct"] = (
    customers["positive_outstanding"]
    / customers["total_invoiced"] * 100
).replace([np.inf, -np.inf], np.nan)

save_csv(
    customers,
    "customer_concentration_and_risk.csv"
)

# Concentration summary.
customer_hhi = (
    customers["invoiced_share_pct"] ** 2
).sum()

customer_concentration_summary = pd.DataFrame([{
    "customer_count": len(customers),
    "total_invoiced": total_customer_invoiced,
    "total_positive_outstanding": total_outstanding,
    "top_5_invoiced_share_pct":
        customers.head(5)["invoiced_share_pct"].sum(),
    "top_10_invoiced_share_pct":
        customers.head(10)["invoiced_share_pct"].sum(),
    "top_5_outstanding_share_pct":
        customers.nlargest(
            5, "positive_outstanding"
        )["outstanding_share_pct"].sum(),
    "customer_invoiced_hhi": customer_hhi
}])

save_csv(
    customer_concentration_summary,
    "customer_concentration_summary.csv"
)

# Top overdue customers by available 90+ invoice count.
customer_overdue = customers.sort_values(
    ["invoices_90_plus", "positive_outstanding"],
    ascending=False
)

save_csv(
    customer_overdue,
    "customer_overdue_risk.csv"
)

# Segment-level analysis.
segment_summary = (
    customers.groupby("segment", dropna=False)
    .agg(
        customer_count=("customer_id", "nunique"),
        invoice_count=("invoice_count", "sum"),
        total_invoiced=("total_invoiced", "sum"),
        total_applied=("total_applied", "sum"),
        positive_outstanding=("positive_outstanding", "sum"),
        overpayment_amount=("overpayment_amount", "sum"),
        invoices_90_plus=("invoices_90_plus", "sum")
    )
    .reset_index()
)

segment_summary["outstanding_share_pct"] = (
    segment_summary["positive_outstanding"]
    / segment_summary["positive_outstanding"].sum()
    * 100
)

save_csv(
    segment_summary,
    "customer_segment_risk.csv"
)

# ==========================================================
# 6. AR AGING ANALYSIS
# ==========================================================

print("\nPHASE 4.4.2 - RECEIVABLES AGING")

aging = data["v_ar_aging_summary"].copy()

require_columns(
    aging,
    [
        "aging_bucket",
        "invoice_count",
        "outstanding_amount",
        "average_days_past_due",
        "unpaid_invoices",
        "partially_paid_invoices"
    ],
    "v_ar_aging_summary"
)

for col in [
    "invoice_count",
    "outstanding_amount",
    "average_days_past_due",
    "unpaid_invoices",
    "partially_paid_invoices"
]:
    aging[col] = pd.to_numeric(
        aging[col],
        errors="coerce"
    )

total_aging_outstanding = aging[
    "outstanding_amount"
].sum()

aging["outstanding_share_pct"] = (
    aging["outstanding_amount"]
    / total_aging_outstanding * 100
    if total_aging_outstanding > 0 else np.nan
)

aging["invoice_count_share_pct"] = (
    aging["invoice_count"]
    / aging["invoice_count"].sum() * 100
)

aging = aging.sort_values(
    "outstanding_amount",
    ascending=False
)

save_csv(
    aging,
    "ar_aging_distribution.csv"
)

# ==========================================================
# 7. VENDOR CONCENTRATION
# ==========================================================

print("\nPHASE 4.4.3 - VENDOR CONCENTRATION")

vendors = data["v_ap_vendor_summary"].copy()

require_columns(
    vendors,
    [
        "vendor",
        "currency",
        "bill_count",
        "total_billed",
        "paid_amount",
        "unpaid_or_partial_amount",
        "paid_bills",
        "open_bills",
        "partial_bills",
        "records_to_review"
    ],
    "v_ap_vendor_summary"
)

vendor_numeric = [
    "bill_count",
    "total_billed",
    "paid_amount",
    "unpaid_or_partial_amount",
    "paid_bills",
    "open_bills",
    "partial_bills",
    "records_to_review"
]

for col in vendor_numeric:
    vendors[col] = pd.to_numeric(
        vendors[col],
        errors="coerce"
    )

# Vendor ranking must be within currency.
vendor_results = []

for currency, group in vendors.groupby(
    "currency",
    dropna=False
):

    group = group.copy()

    currency_total = group["total_billed"].sum()

    group["billed_share_pct"] = (
        group["total_billed"] / currency_total * 100
        if currency_total > 0 else np.nan
    )

    group = group.sort_values(
        "total_billed",
        ascending=False
    )

    group["cumulative_billed_share_pct"] = (
        group["billed_share_pct"].cumsum()
    )

    group["vendor_rank_in_currency"] = np.arange(
        1, len(group) + 1
    )

    group["currency_total_billed"] = currency_total

    group["unpaid_share_of_billed_pct"] = (
        group["unpaid_or_partial_amount"]
        / group["total_billed"] * 100
    ).replace([np.inf, -np.inf], np.nan)

    group["paid_share_of_billed_pct"] = (
        group["paid_amount"]
        / group["total_billed"] * 100
    ).replace([np.inf, -np.inf], np.nan)

    vendor_results.append(group)

vendor_concentration = pd.concat(
    vendor_results,
    ignore_index=True
)

save_csv(
    vendor_concentration,
    "vendor_concentration_by_currency.csv"
)

# ==========================================================
# 8. VENDOR PAYMENT BEHAVIOUR
# ==========================================================

print("\nPHASE 4.4.4 - VENDOR PAYMENT BEHAVIOUR")

ap = data["v_ap_supplementary_clean"].copy()

require_columns(
    ap,
    [
        "apid",
        "vendor",
        "invoice_date",
        "due_date",
        "amount",
        "currency",
        "payment_status",
        "paid_date",
        "payment_date_check"
    ],
    "v_ap_supplementary_clean"
)

for col in ["invoice_date", "due_date", "paid_date"]:
    ap[col] = pd.to_datetime(
        ap[col],
        errors="coerce"
    )

ap["amount"] = pd.to_numeric(
    ap["amount"],
    errors="coerce"
)

ap["days_to_payment_after_due"] = (
    ap["paid_date"] - ap["due_date"]
).dt.days

ap["days_from_invoice_to_payment"] = (
    ap["paid_date"] - ap["invoice_date"]
).dt.days

ap["has_paid_date"] = ap["paid_date"].notna()

ap["paid_after_due"] = (
    ap["has_paid_date"]
    & (ap["days_to_payment_after_due"] > 0)
)

ap["paid_on_or_before_due"] = (
    ap["has_paid_date"]
    & (ap["days_to_payment_after_due"] <= 0)
)

ap["paid_before_invoice_date"] = (
    ap["has_paid_date"]
    & (ap["paid_date"] < ap["invoice_date"])
)

ap["invalid_invoice_due_sequence"] = (
    ap["invoice_date"].notna()
    & ap["due_date"].notna()
    & (ap["invoice_date"] > ap["due_date"])
)

save_csv(
    ap,
    "ap_invoice_payment_timing_detail.csv"
)

# Summarise vendor payment timing within currency.
ap_vendor_results = []

for (vendor, currency), group in ap.groupby(
    ["vendor", "currency"],
    dropna=False
):

    paid = group[group["has_paid_date"]].copy()

    valid_paid = paid[
        paid["days_to_payment_after_due"].notna()
        & ~paid["paid_before_invoice_date"]
    ]

    late = valid_paid[
        valid_paid["days_to_payment_after_due"] > 0
    ]

    on_time = valid_paid[
        valid_paid["days_to_payment_after_due"] <= 0
    ]

    ap_vendor_results.append({
        "vendor": vendor,
        "currency": currency,
        "invoice_records": len(group),
        "total_invoice_amount": group["amount"].sum(),
        "records_with_paid_date": len(paid),
        "records_without_paid_date":
            group["paid_date"].isna().sum(),
        "valid_paid_records": len(valid_paid),
        "late_paid_records": len(late),
        "on_time_paid_records": len(on_time),
        "late_payment_rate_pct": (
            len(late) / len(valid_paid) * 100
            if len(valid_paid) else np.nan
        ),
        "average_days_after_due": (
            valid_paid[
                "days_to_payment_after_due"
            ].mean()
            if len(valid_paid) else np.nan
        ),
        "median_days_after_due": (
            valid_paid[
                "days_to_payment_after_due"
            ].median()
            if len(valid_paid) else np.nan
        ),
        "invalid_invoice_due_sequences":
            group["invalid_invoice_due_sequence"].sum(),
        "paid_before_invoice_date":
            group["paid_before_invoice_date"].sum()
    })

ap_vendor_timing = pd.DataFrame(ap_vendor_results)

save_csv(
    ap_vendor_timing,
    "vendor_payment_behaviour_by_currency.csv"
)

# ==========================================================
# 9. FLI ACCOUNT-LEVEL RISK
# ==========================================================

print("\nPHASE 4.4.5 - FLI ACCOUNT RISK")

accounts = data["v_fli_account_summary"].copy()

require_columns(
    accounts,
    [
        "account_id",
        "account_name",
        "account_type",
        "currency",
        "recorded_account_balance",
        "sales_invoice_count",
        "total_sales_invoiced",
        "vendor_bill_count",
        "total_vendor_billed",
        "invoice_linked_payment_count",
        "invoice_linked_payment_amount",
        "bill_linked_payment_count",
        "bill_linked_payment_amount",
        "bank_transaction_count",
        "raw_signed_bank_transaction_total",
        "bank_sign_inconsistent_count",
        "adjustment_count",
        "raw_adjustment_total"
    ],
    "v_fli_account_summary"
)

account_numeric = [
    "recorded_account_balance",
    "sales_invoice_count",
    "total_sales_invoiced",
    "vendor_bill_count",
    "total_vendor_billed",
    "invoice_linked_payment_count",
    "invoice_linked_payment_amount",
    "bill_linked_payment_count",
    "bill_linked_payment_amount",
    "bank_transaction_count",
    "raw_signed_bank_transaction_total",
    "bank_sign_inconsistent_count",
    "adjustment_count",
    "raw_adjustment_total"
]

for col in account_numeric:
    accounts[col] = pd.to_numeric(
        accounts[col],
        errors="coerce"
    )

accounts["has_bank_sign_inconsistency"] = (
    accounts["bank_sign_inconsistent_count"] > 0
)

accounts["has_adjustments"] = (
    accounts["adjustment_count"] > 0
)

accounts["has_negative_raw_adjustment_total"] = (
    accounts["raw_adjustment_total"] < 0
)

accounts["has_bank_activity"] = (
    accounts["bank_transaction_count"] > 0
)

accounts["account_review_flags"] = (
    accounts["has_bank_sign_inconsistency"].astype(int)
    + accounts["has_adjustments"].astype(int)
    + accounts["has_negative_raw_adjustment_total"].astype(int)
)

# Keep currencies separate.
accounts = accounts.sort_values(
    ["currency", "account_review_flags"],
    ascending=[True, False]
)

save_csv(
    accounts,
    "fli_account_risk_summary.csv"
)

# ==========================================================
# 10. PAYMENT REFERENCE AND ACCOUNT CHECKS
# ==========================================================

print("\nPHASE 4.4.6 - PAYMENT REFERENCE RISK")

payments = data["v_fli_payment_clean"].copy()

require_columns(
    payments,
    [
        "payment_id",
        "invoice_id",
        "bill_id",
        "amount",
        "payment_date",
        "transaction_fee",
        "payment_reference_type",
        "account_match_check",
        "data_check"
    ],
    "v_fli_payment_clean"
)

payment_summary = pd.DataFrame([{
    "total_payment_records": len(payments),
    "invoice_only_records":
        (payments["payment_reference_type"] == "INVOICE ONLY").sum(),
    "bill_only_records":
        (payments["payment_reference_type"] == "BILL ONLY").sum(),
    "invoice_and_bill_records":
        (payments["payment_reference_type"] == "INVOICE AND BILL").sum(),
    "unassigned_records":
        (payments["payment_reference_type"] == "UNASSIGNED").sum(),
    "different_account_records":
        (payments["account_match_check"] == "DIFFERENT ACCOUNTS").sum(),
    "same_account_records":
        (payments["account_match_check"] == "SAME ACCOUNT").sum(),
    "invalid_data_records":
        (payments["data_check"] != "VALID").sum()
}])

save_csv(
    payment_summary,
    "fli_payment_reference_risk_summary.csv"
)

payment_issues = payments[
    (payments["account_match_check"] == "DIFFERENT ACCOUNTS")
    | (payments["data_check"] != "VALID")
    | (payments["payment_reference_type"] == "UNASSIGNED")
].copy()

save_csv(
    payment_issues,
    "fli_payment_records_for_review.csv"
)

# ==========================================================
# 11. CHARTS
# ==========================================================

print("\nPHASE 4.4.7 - GENERATING CHARTS")

sns.set_theme(style="whitegrid")

# Chart 1: Top 10 customers by invoiced amount.
top_customers = customers.head(10).sort_values(
    "total_invoiced"
)

plt.figure(figsize=(12, 7))

sns.barplot(
    data=top_customers,
    x="total_invoiced",
    y="customer_name"
)

plt.title("Top 10 Customers by Total Invoiced")
plt.xlabel("Total Invoiced")
plt.ylabel("Customer")

plt.tight_layout()

plt.savefig(
    os.path.join(CHART_DIR, "top_10_customers.png"),
    dpi=300
)

plt.close()

# Chart 2: Top 10 customers by outstanding exposure.
top_outstanding = customers.nlargest(
    10, "positive_outstanding"
).sort_values("positive_outstanding")

plt.figure(figsize=(12, 7))

sns.barplot(
    data=top_outstanding,
    x="positive_outstanding",
    y="customer_name"
)

plt.title("Top 10 Customers by Positive Outstanding")
plt.xlabel("Positive Outstanding")
plt.ylabel("Customer")

plt.tight_layout()

plt.savefig(
    os.path.join(CHART_DIR, "top_10_outstanding_customers.png"),
    dpi=300
)

plt.close()

# Chart 3: AR aging distribution.
plt.figure(figsize=(10, 6))

sns.barplot(
    data=aging,
    x="aging_bucket",
    y="outstanding_amount"
)

plt.title("AR Outstanding by Aging Bucket")
plt.xlabel("Aging Bucket")
plt.ylabel("Outstanding Amount")

plt.tight_layout()

plt.savefig(
    os.path.join(CHART_DIR, "ar_aging_distribution.png"),
    dpi=300
)

plt.close()

# Chart 4: Vendor concentration, one chart per currency.
for currency, group in vendor_concentration.groupby("currency"):

    top = group.nlargest(10, "total_billed").sort_values(
        "total_billed"
    )

    plt.figure(figsize=(11, 6))

    sns.barplot(
        data=top,
        x="total_billed",
        y="vendor"
    )

    plt.title(
        f"Top Vendors by Billed Amount - {currency}"
    )

    plt.xlabel(f"Total Billed ({currency})")
    plt.ylabel("Vendor")

    plt.tight_layout()

    safe_currency = str(currency).replace("/", "_")

    plt.savefig(
        os.path.join(
            CHART_DIR,
            f"vendor_concentration_{safe_currency}.png"
        ),
        dpi=300
    )

    plt.close()

# Chart 5: Vendor late payment rate.
chart_data = ap_vendor_timing.dropna(
    subset=["late_payment_rate_pct"]
).copy()

if not chart_data.empty:

    chart_data = chart_data.sort_values(
        "late_payment_rate_pct",
        ascending=False
    ).head(15)

    chart_data["vendor_currency"] = (
        chart_data["vendor"].astype(str)
        + " ("
        + chart_data["currency"].astype(str)
        + ")"
    )

    plt.figure(figsize=(12, 7))

    sns.barplot(
        data=chart_data.sort_values("late_payment_rate_pct"),
        x="late_payment_rate_pct",
        y="vendor_currency"
    )

    plt.title("Vendor Late Payment Rate")
    plt.xlabel("Late Payment Rate (%)")
    plt.ylabel("Vendor and Currency")

    plt.tight_layout()

    plt.savefig(
        os.path.join(CHART_DIR, "vendor_late_payment_rate.png"),
        dpi=300
    )

    plt.close()

# ==========================================================
# 12. FINAL EXECUTION SUMMARY
# ==========================================================

print("\n" + "=" * 65)
print("PHASE 4.4 EXECUTION COMPLETED")
print("=" * 65)

print("\nOutput folder:")
print(OUTPUT_DIR)

print("\nFiles generated:")
for filename in sorted(os.listdir(OUTPUT_DIR)):
    print("-", filename)

print("\nCharts generated:")
for filename in sorted(os.listdir(CHART_DIR)):
    print("-", filename)

print("\nIMPORTANT:")
print("1. Vendor amounts are analysed separately by currency.")
print("2. FLI account amounts are not combined across currencies.")
print("3. Customer 90+ invoice counts are not overdue amounts.")
print("4. AP invoice amounts are not treated as actual paid amounts.")
print("5. Payment/account flags are investigation indicators.")
print("6. No records have been deleted or modified.")

print("\nPHASE 4.4 SCRIPT FINISHED.")


# ============================================================
# CASHFLOW IQ — PHASE 4.2
# MONTHLY FINANCIAL TRENDS
# ============================================================

import pandas as pd
import numpy as np
import matplotlib.pyplot as plt
import seaborn as sns

from pathlib import Path
from getpass import getpass
from sqlalchemy import create_engine, URL

# ------------------------------------------------------------
# 1. MYSQL CONNECTION
# ------------------------------------------------------------

DB_USER = input("MySQL username: ")
DB_PASSWORD = getpass("MySQL password: ")

url = URL.create(
    "mysql+pymysql",
    username=DB_USER,
    password=DB_PASSWORD,
    host="localhost",
    port=3306,
    database="cashflow_iq"
)

engine = create_engine(url)

with engine.connect() as conn:
    print("MySQL connected successfully!")

# ------------------------------------------------------------
# 2. OUTPUT FOLDERS
# ------------------------------------------------------------

BASE_DIR = Path(__file__).resolve().parent

OUTPUT = BASE_DIR / "04_outputs" / "phase4" / "monthly_trends"
CHARTS = OUTPUT / "charts"

OUTPUT.mkdir(parents=True, exist_ok=True)
CHARTS.mkdir(parents=True, exist_ok=True)

sns.set_theme(style="whitegrid")

# ------------------------------------------------------------
# 3. LOAD REPORTING VIEWS
# ------------------------------------------------------------

view_names = [
    "v_ar_monthly_summary",
    "v_ar_monthly_collections",
    "v_ap_supplementary_clean",
    "v_fli_monthly_sales_summary",
    "v_fli_monthly_bill_summary",
    "v_fli_monthly_payment_summary",
    "v_fli_monthly_adjustment_summary",
    "v_fli_monthly_bank_summary"
]

data = {}

for view in view_names:

    df = pd.read_sql(
        f"SELECT * FROM `{view}`",
        engine
    )

    data[view] = df

    print(
        f"{view}: {df.shape[0]} rows, "
        f"{df.shape[1]} columns"
    )

# ------------------------------------------------------------
# 4. MONTHLY AGGREGATION FUNCTION
# ------------------------------------------------------------

def prepare_monthly(
    df,
    date_col,
    sum_cols,
    weighted_cols=None,
    count_col=None
):

    weighted_cols = weighted_cols or {}

    df = df.copy()

    df[date_col] = pd.to_datetime(
        df[date_col],
        errors="coerce",
        dayfirst=True
    )

    df = df.dropna(subset=[date_col])

    df["month"] = (
        df[date_col].dt.to_period("M").dt.to_timestamp()
    )

    # Numeric conversion
    for col in sum_cols:
        df[col] = pd.to_numeric(
            df[col], errors="coerce"
        )

    for col in weighted_cols:
        df[col] = pd.to_numeric(
            df[col], errors="coerce"
        )

    monthly = df.groupby("month").agg(
        {col: "sum" for col in sum_cols}
    )

    # Weighted averages prevent averaging averages
    for avg_col, weight_col in weighted_cols.items():

        numerator = (
            df[avg_col] * df[weight_col]
        ).groupby(df["month"]).sum(min_count=1)

        denominator = (
            df[weight_col]
            .where(df[avg_col].notna())
            .groupby(df["month"])
            .sum(min_count=1)
        )

        monthly[avg_col] = (
            numerator / denominator.replace(0, np.nan)
        )

    return monthly.sort_index()

# ------------------------------------------------------------
# 5. ACCOUNTS RECEIVABLE — INVOICING
# ------------------------------------------------------------

ar_invoice = prepare_monthly(
    data["v_ar_monthly_summary"],
    date_col="invoice_month",
    sum_cols=[
        "invoice_count",
        "active_customers",
        "invoiced_amount"
    ]
)

ar_invoice["average_invoice_amount"] = (
    ar_invoice["invoiced_amount"] /
    ar_invoice["invoice_count"].replace(0, np.nan)
)

ar_invoice.to_csv(
    OUTPUT / "ar_monthly_invoicing.csv"
)

# ------------------------------------------------------------
# 6. ACCOUNTS RECEIVABLE — COLLECTIONS
# ------------------------------------------------------------

ar_collections = prepare_monthly(
    data["v_ar_monthly_collections"],
    date_col="collection_month",
    sum_cols=[
        "application_count",
        "unique_payments",
        "invoices_paid",
        "total_collected"
    ]
)

ar_collections["average_application_amount"] = (
    ar_collections["total_collected"] /
    ar_collections["application_count"].replace(0, np.nan)
)

ar_collections.to_csv(
    OUTPUT / "ar_monthly_collections.csv"
)

# ------------------------------------------------------------
# 7. ACCOUNTS PAYABLE — SUPPLEMENTARY DATA
# ------------------------------------------------------------

ap = data["v_ap_supplementary_clean"].copy()

ap["invoice_date"] = pd.to_datetime(
    ap["invoice_date"],
    errors="coerce",
    dayfirst=True
)

ap["paid_date"] = pd.to_datetime(
    ap["paid_date"],
    errors="coerce",
    dayfirst=True
)

ap["amount"] = pd.to_numeric(
    ap["amount"],
    errors="coerce"
)

ap["invoice_month"] = (
    ap["invoice_date"].dt.to_period("M")
    .dt.to_timestamp()
)

ap["paid_month"] = (
    ap["paid_date"].dt.to_period("M")
    .dt.to_timestamp()
)

ap_invoicing = ap.dropna(
    subset=["invoice_month"]
).groupby("invoice_month").agg(
    bill_count=("amount", "count"),
    total_billed=("amount", "sum"),
    average_bill_amount=("amount", "mean")
)

ap_paid_records = ap.dropna(
    subset=["paid_month"]
).groupby("paid_month").agg(
    records_with_paid_date=("paid_date", "count")
)

ap_invoicing.to_csv(
    OUTPUT / "ap_monthly_invoicing.csv"
)

ap_paid_records.to_csv(
    OUTPUT / "ap_monthly_paid_records.csv"
)

# IMPORTANT:
# paid_date availability is not the same as actual cash paid.
# Do not use invoice amount as payment amount.

# ------------------------------------------------------------
# 8. FINANCIAL LEDGER — SALES
# ------------------------------------------------------------

fli_sales = prepare_monthly(
    data["v_fli_monthly_sales_summary"],
    date_col="invoice_month",
    sum_cols=[
        "invoice_count",
        "active_accounts",
        "total_invoiced"
    ]
)

fli_sales["average_invoice_amount"] = (
    fli_sales["total_invoiced"] /
    fli_sales["invoice_count"].replace(0, np.nan)
)

fli_sales.to_csv(
    OUTPUT / "fli_monthly_sales.csv"
)

# ------------------------------------------------------------
# 9. FINANCIAL LEDGER — VENDOR BILLS
# ------------------------------------------------------------

fli_bills = prepare_monthly(
    data["v_fli_monthly_bill_summary"],
    date_col="bill_due_month",
    sum_cols=[
        "bill_count",
        "active_accounts",
        "total_billed"
    ]
)

fli_bills["average_bill_amount"] = (
    fli_bills["total_billed"] /
    fli_bills["bill_count"].replace(0, np.nan)
)

fli_bills.to_csv(
    OUTPUT / "fli_monthly_bills.csv"
)

# ------------------------------------------------------------
# 10. FINANCIAL LEDGER — PAYMENTS
# ------------------------------------------------------------

fli_payments = prepare_monthly(
    data["v_fli_monthly_payment_summary"],
    date_col="payment_month",
    sum_cols=[
        "payment_count",
        "total_payment_amount",
        "total_transaction_fees"
    ]
)

fli_payments["average_payment_amount"] = (
    fli_payments["total_payment_amount"] /
    fli_payments["payment_count"].replace(0, np.nan)
)

fli_payments["fee_to_payment_ratio_pct"] = (
    fli_payments["total_transaction_fees"] /
    fli_payments["total_payment_amount"].replace(0, np.nan)
) * 100

fli_payments.to_csv(
    OUTPUT / "fli_monthly_payments.csv"
)

# ------------------------------------------------------------
# 11. FINANCIAL LEDGER — ADJUSTMENTS
# ------------------------------------------------------------

fli_adjustments = prepare_monthly(
    data["v_fli_monthly_adjustment_summary"],
    date_col="adjustment_month",
    sum_cols=[
        "adjustment_count",
        "raw_adjustment_total",
        "negative_adjustment_count",
        "positive_adjustment_count"
    ]
)

fli_adjustments["average_adjustment_amount"] = (
    fli_adjustments["raw_adjustment_total"] /
    fli_adjustments["adjustment_count"].replace(0, np.nan)
)

fli_adjustments.to_csv(
    OUTPUT / "fli_monthly_adjustments.csv"
)

# ------------------------------------------------------------
# 12. FINANCIAL LEDGER — BANK
# ------------------------------------------------------------

fli_bank = prepare_monthly(
    data["v_fli_monthly_bank_summary"],
    date_col="transaction_month",
    sum_cols=[
        "transaction_count",
        "raw_signed_transaction_total",
        "sign_inconsistent_count"
    ],
    weighted_cols={
        "average_raw_transaction_amount": "transaction_count"
    }
)

fli_bank.to_csv(
    OUTPUT / "fli_monthly_bank_activity.csv"
)

# ------------------------------------------------------------
# 13. MONTH-OVER-MONTH GROWTH
# ------------------------------------------------------------

def add_mom_growth(df, columns):

    df = df.copy()

    for col in columns:

        df[f"{col}_mom_pct"] = (
            df[col].pct_change(fill_method=None) * 100
        )

    return df


ar_invoice = add_mom_growth(
    ar_invoice,
    ["invoiced_amount", "invoice_count"]
)

ar_collections = add_mom_growth(
    ar_collections,
    ["total_collected"]
)

fli_sales = add_mom_growth(
    fli_sales,
    ["total_invoiced"]
)

fli_bills = add_mom_growth(
    fli_bills,
    ["total_billed"]
)

fli_payments = add_mom_growth(
    fli_payments,
    ["total_payment_amount"]
)

fli_adjustments = add_mom_growth(
    fli_adjustments,
    ["raw_adjustment_total"]
)

fli_bank = add_mom_growth(
    fli_bank,
    ["raw_signed_transaction_total"]
)

# Re-export with growth columns
ar_invoice.to_csv(
    OUTPUT / "ar_monthly_invoicing.csv"
)

ar_collections.to_csv(
    OUTPUT / "ar_monthly_collections.csv"
)

fli_sales.to_csv(
    OUTPUT / "fli_monthly_sales.csv"
)

fli_bills.to_csv(
    OUTPUT / "fli_monthly_bills.csv"
)

fli_payments.to_csv(
    OUTPUT / "fli_monthly_payments.csv"
)

fli_adjustments.to_csv(
    OUTPUT / "fli_monthly_adjustments.csv"
)

fli_bank.to_csv(
    OUTPUT / "fli_monthly_bank_activity.csv"
)

# ------------------------------------------------------------
# 14. TREND VISUALIZATION FUNCTION
# ------------------------------------------------------------

def plot_trend(df, column, title, filename):

    series = df[column].dropna()

    if series.empty:
        print("Skipping empty chart:", title)
        return

    plt.figure(figsize=(12, 5))

    plt.plot(
        series.index,
        series.values,
        marker="o",
        linewidth=2
    )

    plt.title(title)
    plt.xlabel("Month")
    plt.ylabel(column.replace("_", " ").title())

    plt.xticks(rotation=45)
    plt.tight_layout()

    plt.savefig(
        CHARTS / filename,
        dpi=150,
        bbox_inches="tight"
    )

    plt.close()


# AR
plot_trend(
    ar_invoice,
    "invoiced_amount",
    "Monthly AR Invoicing",
    "01_ar_invoicing.png"
)

plot_trend(
    ar_collections,
    "total_collected",
    "Monthly AR Collections",
    "02_ar_collections.png"
)

# AP
plot_trend(
    ap_invoicing,
    "total_billed",
    "Monthly AP Invoicing",
    "03_ap_invoicing.png"
)

# FLI
plot_trend(
    fli_sales,
    "total_invoiced",
    "Monthly FLI Sales",
    "04_fli_sales.png"
)

plot_trend(
    fli_bills,
    "total_billed",
    "Monthly FLI Vendor Bills",
    "05_fli_bills.png"
)

plot_trend(
    fli_payments,
    "total_payment_amount",
    "Monthly FLI Payments",
    "06_fli_payments.png"
)

plot_trend(
    fli_adjustments,
    "raw_adjustment_total",
    "Monthly FLI Adjustments",
    "07_fli_adjustments.png"
)

plot_trend(
    fli_bank,
    "raw_signed_transaction_total",
    "Monthly FLI Signed Bank Activity",
    "08_fli_bank_activity.png"
)

# ------------------------------------------------------------
# 15. SUMMARY STATISTICS
# ------------------------------------------------------------

trend_datasets = {
    "AR Invoicing": (
        ar_invoice, "invoiced_amount"
    ),
    "AR Collections": (
        ar_collections, "total_collected"
    ),
    "AP Invoicing": (
        ap_invoicing, "total_billed"
    ),
    "FLI Sales": (
        fli_sales, "total_invoiced"
    ),
    "FLI Bills": (
        fli_bills, "total_billed"
    ),
    "FLI Payments": (
        fli_payments, "total_payment_amount"
    ),
    "FLI Adjustments": (
        fli_adjustments, "raw_adjustment_total"
    ),
    "FLI Bank": (
        fli_bank, "raw_signed_transaction_total"
    )
}

summary = []

for name, (df, col) in trend_datasets.items():

    s = df[col].dropna()

    if s.empty:
        continue

    summary.append({
        "dataset": name,
        "months": len(s),
        "total": s.sum(),
        "monthly_average": s.mean(),
        "monthly_median": s.median(),
        "maximum": s.max(),
        "maximum_month": s.idxmax(),
        "minimum": s.min(),
        "minimum_month": s.idxmin()
    })

summary_df = pd.DataFrame(summary)

summary_df.to_csv(
    OUTPUT / "monthly_trend_summary.csv",
    index=False
)

# ------------------------------------------------------------
# 16. FINAL STATUS
# ------------------------------------------------------------

print("\n======================================")
print("CASHFLOW IQ — PHASE 4.2 COMPLETE")
print("======================================")

print("\nMONTHLY TREND SUMMARY")
print(summary_df.to_string(index=False))

print("\nOutput location:")
print(OUTPUT)

engine.dispose()


# ================================================================
# CASHFLOW IQ — PHASE 4.2: BUSINESS-FOCUSED EXPLORATORY DATA ANALYSIS
# Reads MySQL source tables; uses Phase 4.1 exports as quality reference.
# Does NOT modify source data.
# ================================================================

from pathlib import Path
from getpass import getpass
import os
import warnings

import numpy as np
import pandas as pd
import matplotlib.pyplot as plt
from sqlalchemy import create_engine, inspect
from urllib.parse import quote_plus

warnings.filterwarnings("ignore", category=FutureWarning)

# --------------------------- PATHS -------------------------------

PROJECT = Path(__file__).resolve().parent.parent

SCRIPT_DIR = PROJECT / "01_scripts"
PHASE_41 = PROJECT / "02_eda" / "CashFlow_IQ_Phase_4_1"
OUTPUT = PROJECT / "02_eda" / "CashFlow_IQ_Phase_4_2"
CHARTS = OUTPUT / "charts"

OUTPUT.mkdir(parents=True, exist_ok=True)
CHARTS.mkdir(parents=True, exist_ok=True)

# Dataset coverage ends on 30 June 2026.
# Use this consistent historical cutoff for date-based analysis.
AS_OF_DATE = pd.Timestamp("2026-06-30")

# ------------------------ DATABASE -------------------------------

DB_HOST = os.getenv("MYSQL_HOST", "localhost")
DB_PORT = os.getenv("MYSQL_PORT", "3306")
DB_NAME = "cashflow_iq"
DB_USER = os.getenv("MYSQL_USER") or input("MySQL username: ")
DB_PASSWORD = os.getenv("MYSQL_PASSWORD") or getpass("MySQL password: ")

connection_url = (
    f"mysql+pymysql://{quote_plus(DB_USER)}:"
    f"{quote_plus(DB_PASSWORD)}@{DB_HOST}:{DB_PORT}/{DB_NAME}"
    "?charset=utf8mb4"
)

engine = create_engine(connection_url, pool_pre_ping=True)

# ------------------------- UTILITIES -----------------------------

audit = []

def log(message, status="INFO"):
    print(f"[{status}] {message}")
    audit.append({"status": status, "message": message})


def save_csv(df, filename):
    path = OUTPUT / filename
    df.to_csv(path, index=False, encoding="utf-8-sig")
    log(f"Saved {filename} ({len(df):,} rows)")
    return path


def parse_dates(df, columns):
    for col in columns:
        if col in df.columns:
            df[col] = pd.to_datetime(df[col], errors="coerce")
    return df


def save_chart(df, x, y, title, filename, xlabel="", ylabel=""):
    if df.empty or x not in df.columns or y not in df.columns:
        return

    chart = df.dropna(subset=[x, y]).copy()
    if chart.empty:
        return

    plt.figure(figsize=(11, 5))
    plt.plot(chart[x].astype(str), chart[y], marker="o")
    plt.title(title)
    plt.xlabel(xlabel or x)
    plt.ylabel(ylabel or y)
    plt.xticks(rotation=45, ha="right")
    plt.grid(alpha=0.25)
    plt.tight_layout()
    plt.savefig(CHARTS / filename, dpi=160)
    plt.close()
    log(f"Saved chart {filename}")


def save_bar(df, x, y, title, filename, xlabel="", ylabel=""):
    if df.empty or x not in df.columns or y not in df.columns:
        return

    chart = df.dropna(subset=[x, y]).copy()
    if chart.empty:
        return

    plt.figure(figsize=(10, 5))
    plt.bar(chart[x].astype(str), chart[y])
    plt.title(title)
    plt.xlabel(xlabel or x)
    plt.ylabel(ylabel or y)
    plt.xticks(rotation=40, ha="right")
    plt.tight_layout()
    plt.savefig(CHARTS / filename, dpi=160)
    plt.close()
    log(f"Saved chart {filename}")


def require_columns(df, table, required):
    missing = sorted(set(required) - set(df.columns))
    if missing:
        raise ValueError(f"{table}: required columns missing: {missing}")


# --------------------- PHASE 4.1 REFERENCE -----------------------

profile_files = [
    "01_source_inventory.csv",
    "02_table_quality_profile.csv",
    "03_column_quality_profile.csv",
    "04_numeric_outlier_profile.csv",
    "05_date_coverage_profile.csv",
    "06_extraction_summary.csv",
]

for filename in profile_files:
    if not (PHASE_41 / filename).exists():
        raise FileNotFoundError(
            f"Missing Phase 4.1 file: {PHASE_41 / filename}"
        )

source_inventory = pd.read_csv(PHASE_41 / "01_source_inventory.csv")
table_quality = pd.read_csv(PHASE_41 / "02_table_quality_profile.csv")
numeric_quality = pd.read_csv(PHASE_41 / "04_numeric_outlier_profile.csv")

save_csv(table_quality, "00_phase_41_quality_reference.csv")
save_csv(numeric_quality, "00_phase_41_outlier_reference.csv")

# ----------------------- LOAD TABLES -----------------------------

required_tables = [
    "customers",
    "invoices",
    "collection_activity",
    "disputes",
    "payments",
    "payment_applications",
    "ap_supplementary",
]

available_tables = set(inspect(engine).get_table_names())
missing_tables = sorted(set(required_tables) - available_tables)

if missing_tables:
    raise RuntimeError(f"Missing required MySQL tables: {missing_tables}")

data = {}

for table in required_tables:
    log(f"Loading {table}")
    data[table] = pd.read_sql(f"SELECT * FROM `{table}`", engine)

customers = data["customers"].copy()
invoices = data["invoices"].copy()
collections = data["collection_activity"].copy()
disputes = data["disputes"].copy()
payments = data["payments"].copy()
applications = data["payment_applications"].copy()
ap = data["ap_supplementary"].copy()

# ----------------------- SCHEMA CHECKS ---------------------------

require_columns(customers, "customers", [
    "customer_id", "customer_name", "segment", "region",
    "payment_terms_days", "credit_limit"
])

require_columns(invoices, "invoices", [
    "invoice_id", "customer_id", "invoice_date",
    "due_date", "invoice_amount", "currency"
])

require_columns(payments, "payments", [
    "payment_id", "customer_id", "payment_date",
    "payment_amount", "unapplied_amount", "remittance_quality"
])

require_columns(applications, "payment_applications", [
    "application_id", "payment_id", "invoice_id",
    "applied_amount", "applied_date"
])

require_columns(collections, "collection_activity", [
    "activity_id", "invoice_id", "customer_id",
    "activity_date", "activity_type", "outcome",
    "promise_to_pay_date"
])

require_columns(disputes, "disputes", [
    "dispute_id", "invoice_id", "customer_id",
    "dispute_date", "reason_code", "amount_disputed",
    "resolved_date", "status"
])

require_columns(ap, "ap_supplementary", [
    "apid", "vendor", "invoice_date", "due_date",
    "amount", "currency", "status", "paid_date"
])

# ----------------------- DATE CONVERSION -------------------------

invoices = parse_dates(invoices, ["invoice_date", "due_date"])
payments = parse_dates(payments, ["payment_date"])
applications = parse_dates(applications, ["applied_date"])
collections = parse_dates(
    collections, ["activity_date", "promise_to_pay_date"]
)
disputes = parse_dates(disputes, ["dispute_date", "resolved_date"])
ap = parse_dates(ap, ["invoice_date", "due_date", "paid_date"])

# Numeric conversion
for df, cols in [
    (invoices, ["invoice_amount"]),
    (payments, ["payment_amount", "unapplied_amount"]),
    (applications, ["applied_amount"]),
    (disputes, ["amount_disputed"]),
    (ap, ["amount"]),
    (customers, ["credit_limit", "payment_terms_days"]),
]:
    for col in cols:
        df[col] = pd.to_numeric(df[col], errors="coerce")

# ----------------------- AR RECONCILIATION -----------------------

application_totals = (
    applications.groupby("invoice_id", dropna=False)
    .agg(
        applied_amount=("applied_amount", "sum"),
        application_count=("application_id", "count")
    )
    .reset_index()
)

ar = invoices.merge(
    application_totals,
    on="invoice_id",
    how="left"
)

ar["applied_amount"] = ar["applied_amount"].fillna(0)
ar["application_count"] = ar["application_count"].fillna(0)
ar["open_balance"] = ar["invoice_amount"] - ar["applied_amount"]

ar["missing_invoice_date"] = ar["invoice_date"].isna()
ar["future_invoice_date"] = ar["invoice_date"] > AS_OF_DATE
ar["invalid_date_sequence"] = (
    ar["due_date"].isna()
    | (ar["due_date"] < ar["invoice_date"])
)
ar["overapplied"] = ar["open_balance"] < -0.01

ar["ar_qualification"] = "QUALIFIED"
ar.loc[ar["missing_invoice_date"], "ar_qualification"] = "MISSING_INVOICE_DATE"
ar.loc[
    ar["future_invoice_date"] & ~ar["missing_invoice_date"],
    "ar_qualification"
] = "FUTURE_INVOICE"
ar.loc[
    ar["invalid_date_sequence"] & ~ar["missing_invoice_date"],
    "ar_qualification"
] = "INVALID_DATE_SEQUENCE"
ar.loc[
    ar["overapplied"],
    "ar_qualification"
] = "OVERAPPLIED_QUARANTINE"

# A qualified date-based AR population, excluding future and invalid dates.
qualified_ar = ar[
    (ar["ar_qualification"] == "QUALIFIED")
    & (ar["invoice_date"] <= AS_OF_DATE)
].copy()

# Positive balances only for overdue/open exposure analysis.
open_ar = qualified_ar[qualified_ar["open_balance"] > 0.01].copy()

open_ar["days_past_due"] = (
    AS_OF_DATE - open_ar["due_date"]
).dt.days.clip(lower=0)

open_ar["aging_bucket"] = pd.cut(
    open_ar["days_past_due"],
    bins=[-1, 0, 30, 60, 90, np.inf],
    labels=["Current", "1-30", "31-60", "61-90", "90+"]
)

# Reconciliation population and exclusion audit
qualification_summary = (
    ar.groupby("ar_qualification", dropna=False)
    .agg(
        invoice_count=("invoice_id", "nunique"),
        invoice_amount=("invoice_amount", "sum"),
        applied_amount=("applied_amount", "sum"),
        open_balance=("open_balance", "sum")
    )
    .reset_index()
)

save_csv(qualification_summary, "01_ar_qualification_summary.csv")
save_csv(
    ar[[
        "invoice_id", "customer_id", "invoice_date", "due_date",
        "invoice_amount", "applied_amount", "open_balance",
        "ar_qualification"
    ]],
    "02_ar_invoice_reconciliation.csv"
)

# Aging
aging = (
    open_ar.groupby("aging_bucket", observed=False)
    .agg(
        invoice_count=("invoice_id", "nunique"),
        open_ar=("open_balance", "sum")
    )
    .reset_index()
)

save_csv(aging, "03_ar_aging_summary.csv")
save_bar(
    aging, "aging_bucket", "open_ar",
    "Qualified Open AR by Aging Bucket",
    "01_ar_aging.png"
)

# Overdue exposure
overdue = open_ar[open_ar["days_past_due"] > 0].copy()

overdue_summary = pd.DataFrame([{
    "as_of_date": AS_OF_DATE.date(),
    "qualified_open_invoice_count": len(open_ar),
    "qualified_open_ar": open_ar["open_balance"].sum(),
    "overdue_invoice_count": len(overdue),
    "overdue_ar": overdue["open_balance"].sum(),
    "overdue_share_of_qualified_open_ar": (
        overdue["open_balance"].sum() / open_ar["open_balance"].sum()
        if open_ar["open_balance"].sum() else np.nan
    )
}])

save_csv(overdue_summary, "04_ar_overdue_exposure.csv")

# Customer-level AR concentration
customer_ar = (
    open_ar.groupby("customer_id")
    .agg(
        open_invoice_count=("invoice_id", "nunique"),
        open_ar=("open_balance", "sum"),
        overdue_ar=("open_balance", lambda x: x[
            open_ar.loc[x.index, "days_past_due"] > 0
        ].sum())
    )
    .reset_index()
    .merge(customers, on="customer_id", how="left")
)

total_open_ar = customer_ar["open_ar"].sum()
customer_ar["share_of_open_ar_pct"] = (
    customer_ar["open_ar"] / total_open_ar * 100
    if total_open_ar else 0
)

customer_ar = customer_ar.sort_values("open_ar", ascending=False)
save_csv(customer_ar, "05_customer_ar_concentration.csv")
save_csv(customer_ar.head(20), "06_top_20_customer_exposure.csv")

save_bar(
    customer_ar.head(15), "customer_id", "open_ar",
    "Top 15 Customers by Qualified Open AR",
    "02_top_customer_ar.png"
)

# ----------------------- CUSTOMER ANALYSIS -----------------------

customer_payment = (
    payments.groupby("customer_id")
    .agg(
        payment_count=("payment_id", "nunique"),
        total_payment_amount=("payment_amount", "sum"),
        total_unapplied_amount=("unapplied_amount", "sum"),
        average_payment_amount=("payment_amount", "mean")
    )
    .reset_index()
)

customer_metrics = (
    customers.merge(customer_ar[[
        "customer_id", "open_invoice_count", "open_ar",
        "overdue_ar", "share_of_open_ar_pct"
    ]], on="customer_id", how="left")
    .merge(customer_payment, on="customer_id", how="left")
)

for col in [
    "open_invoice_count", "open_ar", "overdue_ar",
    "share_of_open_ar_pct", "payment_count",
    "total_payment_amount", "total_unapplied_amount",
    "average_payment_amount"
]:
    customer_metrics[col] = customer_metrics[col].fillna(0)

customer_metrics["open_ar_to_credit_limit_pct"] = np.where(
    customer_metrics["credit_limit"] > 0,
    customer_metrics["open_ar"] /
    customer_metrics["credit_limit"] * 100,
    np.nan
)

customer_metrics["exposure_band"] = pd.cut(
    customer_metrics["open_ar_to_credit_limit_pct"],
    bins=[-np.inf, 25, 50, 75, 100, np.inf],
    labels=["0-25%", "25-50%", "50-75%", "75-100%", "Above 100%"]
)

save_csv(customer_metrics, "07_customer_behavior_and_exposure.csv")

segment_summary = (
    customer_metrics.groupby("segment", dropna=False)
    .agg(
        customer_count=("customer_id", "nunique"),
        open_ar=("open_ar", "sum"),
        overdue_ar=("overdue_ar", "sum"),
        payment_amount=("total_payment_amount", "sum"),
        unapplied_amount=("total_unapplied_amount", "sum"),
        average_credit_limit=("credit_limit", "mean")
    )
    .reset_index()
)

save_csv(segment_summary, "08_customer_segment_summary.csv")
save_bar(
    segment_summary, "segment", "open_ar",
    "Qualified Open AR by Customer Segment",
    "03_segment_ar.png"
)

# ----------------------- PAYMENT ANALYSIS ------------------------

payments["payment_month"] = (
    payments["payment_date"].dt.to_period("M").astype(str)
)

payment_trend = (
    payments.groupby("payment_month")
    .agg(
        payment_count=("payment_id", "nunique"),
        payment_amount=("payment_amount", "sum"),
        unapplied_amount=("unapplied_amount", "sum")
    )
    .reset_index()
)

save_csv(payment_trend, "09_monthly_payment_trend.csv")
save_chart(
    payment_trend, "payment_month", "payment_amount",
    "Monthly Recorded Payments",
    "04_monthly_payments.png"
)

unapplied_summary = pd.DataFrame([{
    "payment_count": payments["payment_id"].nunique(),
    "total_recorded_payments": payments["payment_amount"].sum(),
    "total_unapplied_amount": payments["unapplied_amount"].sum(),
    "payments_with_unapplied_amount": (
        payments["unapplied_amount"].fillna(0) > 0
    ).sum()
}])

save_csv(unapplied_summary, "10_unapplied_payment_summary.csv")

remittance = (
    payments.groupby("remittance_quality", dropna=False)
    .agg(
        payment_count=("payment_id", "nunique"),
        payment_amount=("payment_amount", "sum"),
        unapplied_amount=("unapplied_amount", "sum")
    )
    .reset_index()
)

save_csv(remittance, "11_remittance_quality_summary.csv")

application_summary = (
    applications.groupby("applied_date")
    .agg(
        application_count=("application_id", "nunique"),
        applied_amount=("applied_amount", "sum")
    )
    .reset_index()
)

application_summary["application_month"] = (
    application_summary["applied_date"].dt.to_period("M").astype(str)
)

application_monthly = (
    application_summary.groupby("application_month")
    .agg(
        application_count=("application_count", "sum"),
        applied_amount=("applied_amount", "sum")
    )
    .reset_index()
)

save_csv(application_monthly, "12_monthly_application_summary.csv")
save_csv(
    applications.groupby("payment_id")
    .agg(
        application_count=("application_id", "nunique"),
        total_applied=("applied_amount", "sum")
    )
    .reset_index(),
    "13_payment_allocation_summary.csv"
)

# ----------------------- COLLECTION ANALYSIS --------------------

collections["activity_month"] = (
    collections["activity_date"].dt.to_period("M").astype(str)
)

collection_outcomes = (
    collections.groupby(["activity_type", "outcome"], dropna=False)
    .agg(
        activity_count=("activity_id", "nunique"),
        customer_count=("customer_id", "nunique"),
        invoice_count=("invoice_id", "nunique")
    )
    .reset_index()
)

save_csv(collection_outcomes, "14_collection_outcome_summary.csv")

collection_analysts = (
    collections.groupby("analyst", dropna=False)
    .agg(
        activity_count=("activity_id", "nunique"),
        customer_count=("customer_id", "nunique"),
        invoice_count=("invoice_id", "nunique")
    )
    .reset_index()
)

save_csv(collection_analysts, "15_collection_analyst_activity.csv")

promise_dates = collections[
    collections["promise_to_pay_date"].notna()
].copy()

promise_dates["promise_status_as_of_cutoff"] = np.where(
    promise_dates["promise_to_pay_date"] <= AS_OF_DATE,
    "PROMISE_DATE_REACHED",
    "FUTURE_PROMISE_DATE"
)

promise_summary = (
    promise_dates.groupby("promise_status_as_of_cutoff")
    .agg(
        promise_count=("activity_id", "nunique"),
        customer_count=("customer_id", "nunique"),
        invoice_count=("invoice_id", "nunique")
    )
    .reset_index()
)

save_csv(promise_summary, "16_promise_to_pay_summary.csv")

save_bar(
    collection_outcomes.groupby("outcome", dropna=False)
    ["activity_count"].sum().reset_index(),
    "outcome", "activity_count",
    "Collection Activities by Outcome",
    "05_collection_outcomes.png"
)

# ----------------------- DISPUTE ANALYSIS ------------------------

disputes["resolution_days"] = (
    disputes["resolved_date"] - disputes["dispute_date"]
).dt.days

disputes["is_resolved"] = disputes["resolved_date"].notna()

dispute_reason = (
    disputes.groupby("reason_code", dropna=False)
    .agg(
        dispute_count=("dispute_id", "nunique"),
        disputed_amount=("amount_disputed", "sum"),
        average_disputed_amount=("amount_disputed", "mean")
    )
    .reset_index()
    .sort_values("disputed_amount", ascending=False)
)

save_csv(dispute_reason, "17_dispute_reason_analysis.csv")

dispute_status = (
    disputes.groupby("status", dropna=False)
    .agg(
        dispute_count=("dispute_id", "nunique"),
        disputed_amount=("amount_disputed", "sum")
    )
    .reset_index()
)

save_csv(dispute_status, "18_dispute_status_analysis.csv")

resolved_disputes = disputes[
    disputes["resolution_days"].notna()
    & (disputes["resolution_days"] >= 0)
]

resolution_summary = pd.DataFrame([{
    "total_disputes": disputes["dispute_id"].nunique(),
    "resolved_date_present": disputes["is_resolved"].sum(),
    "unresolved_or_missing_resolution_date": (~disputes["is_resolved"]).sum(),
    "average_resolution_days": resolved_disputes["resolution_days"].mean(),
    "median_resolution_days": resolved_disputes["resolution_days"].median()
}])

save_csv(resolution_summary, "19_dispute_resolution_summary.csv")

save_bar(
    dispute_reason.head(15), "reason_code", "disputed_amount",
    "Disputed Amount by Reason",
    "06_dispute_reasons.png"
)

# ----------------------- AP SUPPLEMENTARY ------------------------

ap["status_normalized"] = ap["status"].astype(str).str.strip().str.upper()
ap["days_to_payment"] = (
    ap["paid_date"] - ap["invoice_date"]
).dt.days

ap["days_vs_due_date"] = (
    ap["paid_date"] - ap["due_date"]
).dt.days

ap["payment_timing"] = np.select(
    [
        ap["days_vs_due_date"].isna(),
        ap["days_vs_due_date"] > 0,
        ap["days_vs_due_date"] <= 0
    ],
    [
        "NOT_PAID_OR_MISSING_DATE",
        "LATE",
        "ON_TIME_OR_EARLY"
    ],
    default="UNCLASSIFIED"
)

ap_currency = (
    ap.groupby(["currency", "status_normalized"], dropna=False)
    .agg(
        invoice_count=("apid", "nunique"),
        gross_invoice_amount=("amount", "sum"),
        average_invoice_amount=("amount", "mean")
    )
    .reset_index()
)

save_csv(ap_currency, "20_ap_currency_status_summary.csv")

ap_vendor = (
    ap.groupby(["vendor", "currency", "status_normalized"], dropna=False)
    .agg(
        invoice_count=("apid", "nunique"),
        gross_invoice_amount=("amount", "sum")
    )
    .reset_index()
)

save_csv(ap_vendor, "21_ap_vendor_summary.csv")

ap_timing = (
    ap[ap["paid_date"].notna()]
    .groupby("currency")
    .agg(
        paid_invoice_count=("apid", "nunique"),
        average_days_to_payment=("days_to_payment", "mean"),
        median_days_to_payment=("days_to_payment", "median"),
        average_days_vs_due_date=("days_vs_due_date", "mean"),
        late_invoice_count=("payment_timing", lambda x: (x == "LATE").sum())
    )
    .reset_index()
)

save_csv(ap_timing, "22_ap_payment_timing_by_currency.csv")

# IMPORTANT:
# No exact outstanding AP amount can be derived for PARTIAL invoices
# because the source does not provide the amount already paid.
# Gross invoice amount is not treated as remaining AP balance.

# ----------------------- ANOMALY FLAGS ---------------------------

invoice_anomalies = ar[
    (ar["invoice_amount"] <= 0)
    | (ar["overapplied"])
    | (ar["invoice_amount"] > ar["invoice_amount"].quantile(0.99))
    | (ar["missing_invoice_date"])
    | (ar["future_invoice_date"])
    | (ar["invalid_date_sequence"])
].copy()

invoice_anomalies["anomaly_reason"] = np.select(
    [
        invoice_anomalies["invoice_amount"] <= 0,
        invoice_anomalies["overapplied"],
        invoice_anomalies["missing_invoice_date"],
        invoice_anomalies["future_invoice_date"],
        invoice_anomalies["invalid_date_sequence"],
        invoice_anomalies["invoice_amount"] >
        ar["invoice_amount"].quantile(0.99)
    ],
    [
        "NONPOSITIVE_INVOICE_AMOUNT",
        "OVERAPPLIED",
        "MISSING_INVOICE_DATE",
        "FUTURE_INVOICE_DATE",
        "INVALID_DATE_SEQUENCE",
        "HIGH_VALUE_INVOICE"
    ],
    default="REVIEW"
)

save_csv(
    invoice_anomalies[[
        "invoice_id", "customer_id", "invoice_date", "due_date",
        "invoice_amount", "applied_amount", "open_balance",
        "ar_qualification", "anomaly_reason"
    ]],
    "23_invoice_anomaly_flags.csv"
)

payment_threshold = payments["payment_amount"].quantile(0.99)

payment_anomalies = payments[
    (payments["payment_amount"] <= 0)
    | (payments["payment_amount"] > payment_threshold)
    | (payments["unapplied_amount"] > 0)
].copy()

payment_anomalies["anomaly_reason"] = np.where(
    payment_anomalies["unapplied_amount"] > 0,
    "HAS_UNAPPLIED_AMOUNT",
    np.where(
        payment_anomalies["payment_amount"] > payment_threshold,
        "HIGH_VALUE_PAYMENT",
        "NONPOSITIVE_PAYMENT"
    )
)

save_csv(payment_anomalies, "24_payment_anomaly_flags.csv")

dispute_threshold = disputes["amount_disputed"].quantile(0.99)

dispute_anomalies = disputes[
    disputes["amount_disputed"] > dispute_threshold
].copy()

dispute_anomalies["anomaly_reason"] = "HIGH_VALUE_DISPUTE"
save_csv(dispute_anomalies, "25_dispute_anomaly_flags.csv")

customer_threshold = customer_metrics["open_ar"].quantile(0.99)

customer_anomalies = customer_metrics[
    (customer_metrics["open_ar"] > customer_threshold)
    | (customer_metrics["open_ar_to_credit_limit_pct"] > 100)
].copy()

customer_anomalies["anomaly_reason"] = np.where(
    customer_anomalies["open_ar_to_credit_limit_pct"] > 100,
    "OPEN_AR_EXCEEDS_CREDIT_LIMIT",
    "HIGH_CUSTOMER_EXPOSURE"
)

save_csv(customer_anomalies, "26_customer_anomaly_flags.csv")

# ----------------------- KPI READINESS ---------------------------

kpi_readiness = pd.DataFrame([
    ["Qualified overdue AR", "QUALIFIED / LIMITED",
     "Qualified invoice population only; not total company AR."],
    ["DSO", "NOT CERTIFIED",
     "Average AR and validated credit-sales basis not established."],
    ["AP payment timing", "DESCRIPTIVE ONLY",
     "Use AP supplementary data by currency; uniform timing warrants caution."],
    ["DPO", "NOT AVAILABLE",
     "Average AP balance and validated purchases/COGS unavailable."],
    ["DIO", "NOT AVAILABLE",
     "Inventory and COGS basis unavailable."],
    ["CCC", "NOT AVAILABLE",
     "DSO, DPO and DIO are not all certified."],
    ["Operating cash flow", "NOT CERTIFIED",
     "Bank signs and balance movements not validated."],
    ["Bank-confirmed settlement", "NOT CERTIFIED",
     "Do not treat fli_payments as bank-confirmed settlement evidence."]
], columns=["metric", "readiness", "reason"])

save_csv(kpi_readiness, "27_kpi_readiness_register.csv")

# ----------------------- AUDIT / README --------------------------

audit.extend([
    {
        "status": "ASSUMPTION",
        "message": (
            "AR analysis uses 2026-06-30 as the historical cutoff "
            "because the core dataset coverage ends on this date."
        )
    },
    {
        "status": "ASSUMPTION",
        "message": (
            "Missing invoice dates, future invoice dates, invalid date "
            "sequences and overapplied invoices are excluded from "
            "qualified open AR analysis and separately reported."
        )
    },
    {
        "status": "LIMITATION",
        "message": (
            "Qualified AR is not total company-wide AR. Do not label "
            "the qualified snapshot as total receivables."
        )
    },
    {
        "status": "LIMITATION",
        "message": (
            "AP supplementary partial invoice balances cannot be "
            "calculated exactly because paid amounts are not supplied."
        )
    },
    {
        "status": "LIMITATION",
        "message": (
            "Collection promise dates are not proof of actual payment."
        )
    },
    {
        "status": "LIMITATION",
        "message": (
            "No DSO, DPO, DIO, CCC or operating cash flow certification."
        )
    },
    {
        "status": "LIMITATION",
        "message": (
            "Financial-ledger tables are not used to certify KPIs or "
            "bank-confirmed settlements."
        )
    },
])

pd.DataFrame(audit).to_csv(
    OUTPUT / "28_analysis_audit_log.csv",
    index=False,
    encoding="utf-8-sig"
)

readme = f"""
CASHFLOW IQ — PHASE 4.2 BUSINESS EDA
===================================

Run date: {pd.Timestamp.now()}
Historical analysis cutoff: {AS_OF_DATE.date()}

OUTPUT
------
CSV analysis files: {OUTPUT}
Charts: {CHARTS}

IMPORTANT INTERPRETATION
-----------------------
1. Qualified AR is not total company-wide AR.
2. Missing invoice dates, future invoice dates, invalid date sequences
   and overapplied invoices are separately flagged.
3. IQR/high-value anomaly flags are review indicators, not proof of error.
4. AP supplementary data supports descriptive payment timing only.
5. Partial AP invoice amounts are not exact outstanding balances.
6. DSO, DPO, DIO, CCC and operating cash flow are not certified.
7. fli_payments is not bank-confirmed settlement evidence.
8. Source tables are read only. No source records are changed or deleted.

Review 28_analysis_audit_log.csv before using any output in Power BI.
"""

(OUTPUT / "README_Phase_4_2.txt").write_text(
    readme, encoding="utf-8"
)

log("PHASE 4.2 COMPLETED SUCCESSFULLY", "SUCCESS")

engine.dispose()

print("\n" + "=" * 65)
print("CASHFLOW IQ — PHASE 4.2 COMPLETED")
print("=" * 65)
print(f"Output folder : {OUTPUT}")
print(f"Charts folder : {CHARTS}")
print("Review 28_analysis_audit_log.csv and README_Phase_4_2.txt")
print("=" * 65)

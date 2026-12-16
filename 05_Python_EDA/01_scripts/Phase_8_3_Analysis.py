
from pathlib import Path
from datetime import datetime
import pandas as pd
import json

# ============================================================
# CASHFLOW IQ — PHASE 8.3 FINAL
# AR ANALYTICS, EXCEPTIONS & POWER BI READINESS
# ============================================================

SCRIPT_DIR = Path(__file__).resolve().parent
BASE = SCRIPT_DIR.parent

INPUT = BASE / "05_phase_8_2_outputs"
OUTPUT = BASE / "06_phase_8_3_outputs"
OUTPUT.mkdir(parents=True, exist_ok=True)

RUN_TIME = datetime.now().isoformat(timespec="seconds")
AS_OF_DATE = pd.Timestamp("2026-06-30")

# Independently reproduced from Phase 8.2 qualified AR input.
EXPECTED_AR = 6621
EXPECTED_OPEN = 1393
EXPECTED_OVERDUE = 950
EXPECTED_P1 = 582

EXPECTED_BUCKETS = {
    "NOT DUE": 443,
    "01-30 DAYS": 191,
    "31-60 DAYS": 126,
    "61-90 DAYS": 51,
    "90+ DAYS": 582,
}

qa = []
readiness = []

print("=" * 70)
print("CASHFLOW IQ — PHASE 8.3 FINAL")
print("=" * 70)
print("Input:", INPUT)
print("Output:", OUTPUT)
print("Reporting cutoff:", AS_OF_DATE.date())

if not INPUT.exists():
    raise FileNotFoundError(f"Input folder missing: {INPUT}")


# ============================================================
# 1. HELPERS
# ============================================================

def load_csv(name, required=True):
    path = INPUT / name

    if not path.exists():
        if required:
            raise FileNotFoundError(str(path))
        print("OPTIONAL FILE NOT FOUND:", name)
        return None

    return pd.read_csv(
        path,
        encoding="utf-8-sig",
        low_memory=False
    )


def save(df, name):
    path = OUTPUT / name
    df.to_csv(
        path,
        index=False,
        encoding="utf-8-sig"
    )
    print("SAVED:", name, "| Rows:", len(df))


def add_qa(check, actual, expected, status, note):
    qa.append({
        "check": check,
        "actual": actual,
        "expected": expected,
        "status": status,
        "note": note
    })


def add_readiness(area, status, dataset, permitted_use, restriction):
    readiness.append({
        "area": area,
        "status": status,
        "dataset": dataset,
        "permitted_use": permitted_use,
        "restriction": restriction
    })


def parse_iso_date(series):
    """
    Parse ISO dates without day-first inference.
    Supports YYYY-MM-DD and ISO datetime strings.
    """
    s = series.astype("string").str.strip()
    s = s.replace({"": pd.NA, "nan": pd.NA, "None": pd.NA})

    parsed = pd.to_datetime(
        s,
        format="%Y-%m-%d",
        errors="coerce"
    )

    remaining = parsed.isna() & s.notna()

    if remaining.any():
        parsed.loc[remaining] = pd.to_datetime(
            s.loc[remaining],
            format="%Y-%m-%d %H:%M:%S",
            errors="coerce"
        )

    remaining = parsed.isna() & s.notna()

    if remaining.any():
        parsed.loc[remaining] = pd.to_datetime(
            s.loc[remaining],
            errors="coerce",
            yearfirst=True
        )

    return parsed


def status_from(condition):
    return "PASS" if bool(condition) else "REVIEW"


# ============================================================
# 2. LOAD AND VALIDATE QUALIFIED AR
# ============================================================

print("\nSTEP 1 — LOADING QUALIFIED AR")

ar = load_csv("03_AR_qualified_only.csv")

required_columns = [
    "invoice_id",
    "customer_id",
    "invoice_date_parsed",
    "due_date_parsed",
    "invoice_amount_numeric",
    "applied_amount_numeric",
    "open_balance_numeric",
    "ar_qualification_normalized"
]

missing = [c for c in required_columns if c not in ar.columns]

if missing:
    raise ValueError(f"Required columns missing: {missing}")

# Preserve identifiers as text.
ar["invoice_id"] = ar["invoice_id"].astype("string").str.strip()
ar["customer_id"] = ar["customer_id"].astype("string").str.strip()

ar["invoice_id"] = ar["invoice_id"].replace("", pd.NA)
ar["customer_id"] = ar["customer_id"].replace("", pd.NA)

ar["invoice_date_parsed"] = parse_iso_date(
    ar["invoice_date_parsed"]
)

ar["due_date_parsed"] = parse_iso_date(
    ar["due_date_parsed"]
)

for col in [
    "invoice_amount_numeric",
    "applied_amount_numeric",
    "open_balance_numeric"
]:
    ar[col] = pd.to_numeric(ar[col], errors="coerce")

ar["ar_qualification_normalized"] = (
    ar["ar_qualification_normalized"]
    .astype("string")
    .str.strip()
    .str.upper()
)

if not ar["ar_qualification_normalized"].eq("QUALIFIED").all():
    raise ValueError("Qualified-only source contains non-qualified records.")

if ar["invoice_id"].isna().any():
    raise ValueError("Missing invoice IDs found.")

if ar["customer_id"].isna().any():
    raise ValueError(
        "Missing customer IDs found. Resolve before creating the Power BI model."
    )

if ar["invoice_id"].duplicated().any():
    raise ValueError("Duplicate invoice IDs found.")

if ar[["invoice_date_parsed", "due_date_parsed"]].isna().any().any():
    raise ValueError("Qualified source contains unparsed invoice/due dates.")

if len(ar) != EXPECTED_AR:
    raise ValueError(
        f"Expected {EXPECTED_AR} qualified rows; found {len(ar)}"
    )

ar["reporting_cutoff"] = AS_OF_DATE


# ============================================================
# 3. OPEN BALANCE CLASSIFICATION
# ============================================================

print("\nSTEP 2 — CLASSIFYING AR BALANCES")

ar["balance_position"] = "MISSING_BALANCE"

ar.loc[
    ar["open_balance_numeric"] > 0,
    "balance_position"
] = "POSITIVE_OPEN"

ar.loc[
    ar["open_balance_numeric"] == 0,
    "balance_position"
] = "ZERO_BALANCE"

ar.loc[
    ar["open_balance_numeric"] < 0,
    "balance_position"
] = "NEGATIVE_BALANCE"

open_ar = ar.loc[
    ar["balance_position"].eq("POSITIVE_OPEN")
].copy()

zero_balance = ar.loc[
    ar["balance_position"].eq("ZERO_BALANCE")
].copy()

negative_balance = ar.loc[
    ar["balance_position"].eq("NEGATIVE_BALANCE")
].copy()

missing_balance = ar.loc[
    ar["balance_position"].eq("MISSING_BALANCE")
].copy()


# ============================================================
# 4. AR AGING
# ============================================================

print("\nSTEP 3 — AR AGING")

open_ar["days_past_due"] = (
    AS_OF_DATE - open_ar["due_date_parsed"]
).dt.days

open_ar["aging_bucket"] = "NOT DUE"

open_ar.loc[
    open_ar["days_past_due"].between(1, 30),
    "aging_bucket"
] = "01-30 DAYS"

open_ar.loc[
    open_ar["days_past_due"].between(31, 60),
    "aging_bucket"
] = "31-60 DAYS"

open_ar.loc[
    open_ar["days_past_due"].between(61, 90),
    "aging_bucket"
] = "61-90 DAYS"

open_ar.loc[
    open_ar["days_past_due"] > 90,
    "aging_bucket"
] = "90+ DAYS"

open_ar["overdue_flag"] = (
    open_ar["days_past_due"] > 0
)

priority_map = {
    "90+ DAYS": "P1",
    "61-90 DAYS": "P2",
    "31-60 DAYS": "P3",
    "01-30 DAYS": "P4",
    "NOT DUE": "MONITOR"
}

priority_sort_map = {
    "P1": 1,
    "P2": 2,
    "P3": 3,
    "P4": 4,
    "MONITOR": 5
}

aging_sort_map = {
    "NOT DUE": 0,
    "01-30 DAYS": 1,
    "31-60 DAYS": 2,
    "61-90 DAYS": 3,
    "90+ DAYS": 4
}

open_ar["collection_priority"] = (
    open_ar["aging_bucket"].map(priority_map)
)

open_ar["aging_bucket_sort"] = (
    open_ar["aging_bucket"].map(aging_sort_map)
)

open_ar["collection_priority_sort"] = (
    open_ar["collection_priority"].map(priority_sort_map)
)

bucket_order = [
    "NOT DUE",
    "01-30 DAYS",
    "31-60 DAYS",
    "61-90 DAYS",
    "90+ DAYS"
]

aging_summary = (
    open_ar.groupby("aging_bucket")
    .agg(
        invoice_count=("invoice_id", "nunique"),
        customer_count=("customer_id", "nunique")
    )
    .reindex(bucket_order, fill_value=0)
    .reset_index()
)

aging_summary["reporting_cutoff"] = AS_OF_DATE.strftime("%d-%m-%Y")

save(
    aging_summary,
    "01_AR_aging_count_summary.csv"
)


# ============================================================
# 5. COLLECTION PRIORITY QUEUE
# ============================================================

print("\nSTEP 4 — COLLECTION PRIORITY QUEUE")

collection_queue = open_ar.loc[
    open_ar["overdue_flag"]
].copy()

collection_queue = collection_queue.sort_values(
    [
        "collection_priority_sort",
        "days_past_due",
        "customer_id",
        "invoice_id"
    ],
    ascending=[True, False, True, True]
)

queue_columns = [
    "invoice_id",
    "customer_id",
    "invoice_date_parsed",
    "due_date_parsed",
    "days_past_due",
    "aging_bucket",
    "aging_bucket_sort",
    "collection_priority",
    "collection_priority_sort",
    "invoice_amount_numeric",
    "applied_amount_numeric",
    "open_balance_numeric"
]

save(
    collection_queue[queue_columns],
    "02_AR_collection_priority_queue.csv"
)


# ============================================================
# 6. CUSTOMER PRIORITIZATION — COUNT BASED
# ============================================================

print("\nSTEP 5 — CUSTOMER PRIORITIZATION")

customer_summary = (
    open_ar.groupby("customer_id")
    .agg(
        qualified_open_invoice_count=("invoice_id", "nunique"),
        overdue_invoice_count=("overdue_flag", "sum"),
        overdue_1_30_count=(
            "aging_bucket",
            lambda x: x.eq("01-30 DAYS").sum()
        ),
        overdue_31_60_count=(
            "aging_bucket",
            lambda x: x.eq("31-60 DAYS").sum()
        ),
        overdue_61_90_count=(
            "aging_bucket",
            lambda x: x.eq("61-90 DAYS").sum()
        ),
        overdue_90_plus_count=(
            "aging_bucket",
            lambda x: x.eq("90+ DAYS").sum()
        ),
        oldest_days_past_due=("days_past_due", "max")
    )
    .reset_index()
)

customer_summary["customer_priority"] = "MONITOR"

customer_summary.loc[
    customer_summary["overdue_1_30_count"] > 0,
    "customer_priority"
] = "P4"

customer_summary.loc[
    customer_summary["overdue_31_60_count"] > 0,
    "customer_priority"
] = "P3"

customer_summary.loc[
    customer_summary["overdue_61_90_count"] > 0,
    "customer_priority"
] = "P2"

customer_summary.loc[
    customer_summary["overdue_90_plus_count"] > 0,
    "customer_priority"
] = "P1"

customer_summary["customer_priority_sort"] = (
    customer_summary["customer_priority"].map(priority_sort_map)
)

customer_summary = customer_summary.sort_values(
    [
        "customer_priority_sort",
        "overdue_90_plus_count",
        "overdue_61_90_count",
        "overdue_31_60_count",
        "overdue_1_30_count",
        "qualified_open_invoice_count"
    ],
    ascending=[True, False, False, False, False, False]
)

customer_summary.insert(
    0,
    "priority_rank",
    range(1, len(customer_summary) + 1)
)

save(
    customer_summary,
    "03_AR_customer_priority_count_analysis.csv"
)

save(
    customer_summary.head(20),
    "04_AR_top_20_customer_priority.csv"
)


# ============================================================
# 7. CUSTOMER DIMENSION
# ============================================================

print("\nSTEP 6 — POWER BI CUSTOMER DIMENSION")

customer_dimension = (
    ar.groupby("customer_id")
    .agg(
        qualified_invoice_count=("invoice_id", "nunique")
    )
    .reset_index()
)

customer_open_counts = (
    open_ar.groupby("customer_id")
    .agg(
        open_invoice_count=("invoice_id", "nunique"),
        overdue_invoice_count=("overdue_flag", "sum")
    )
    .reset_index()
)

customer_dimension = customer_dimension.merge(
    customer_open_counts,
    on="customer_id",
    how="left",
    validate="one_to_one"
)

customer_dimension[
    ["open_invoice_count", "overdue_invoice_count"]
] = customer_dimension[
    ["open_invoice_count", "overdue_invoice_count"]
].fillna(0).astype(int)

save(
    customer_dimension,
    "05_DimCustomer_Qualified.csv"
)


# ============================================================
# 8. DATE DIMENSION
# ============================================================

print("\nSTEP 7 — POWER BI DATE DIMENSION")

min_date = min(
    ar["invoice_date_parsed"].min(),
    ar["due_date_parsed"].min()
)

max_date = max(
    ar["invoice_date_parsed"].max(),
    ar["due_date_parsed"].max(),
    AS_OF_DATE
)

dates = pd.date_range(
    min_date.normalize(),
    max_date.normalize(),
    freq="D"
)

date_dimension = pd.DataFrame({"date": dates})

date_dimension["date_key"] = (
    date_dimension["date"].dt.strftime("%Y%m%d").astype(int)
)

date_dimension["year"] = date_dimension["date"].dt.year

date_dimension["quarter"] = (
    "Q" + date_dimension["date"].dt.quarter.astype(str)
)

date_dimension["month_number"] = date_dimension["date"].dt.month

date_dimension["month_name"] = (
    date_dimension["date"].dt.strftime("%B")
)

date_dimension["year_month"] = (
    date_dimension["date"].dt.strftime("%Y-%m")
)

date_dimension["year_month_sort"] = (
    date_dimension["date"].dt.year * 100
    + date_dimension["date"].dt.month
)

date_dimension["day"] = date_dimension["date"].dt.day

save(
    date_dimension,
    "06_DimDate.csv"
)


# ============================================================
# 9. MONTHLY INVOICE TREND
# ============================================================

print("\nSTEP 8 — MONTHLY QUALIFIED INVOICE TREND")

ar["invoice_month"] = (
    ar["invoice_date_parsed"].dt.to_period("M").astype(str)
)

open_ar["invoice_month"] = (
    open_ar["invoice_date_parsed"].dt.to_period("M").astype(str)
)

monthly_trend = (
    ar.groupby("invoice_month")
    .agg(
        qualified_invoice_count=("invoice_id", "nunique"),
        customer_count=("customer_id", "nunique")
    )
    .reset_index()
)

monthly_open = (
    open_ar.groupby("invoice_month")
    .agg(
        positive_open_invoice_count=("invoice_id", "nunique"),
        overdue_invoice_count=("overdue_flag", "sum")
    )
    .reset_index()
)

monthly_trend = monthly_trend.merge(
    monthly_open,
    on="invoice_month",
    how="left",
    validate="one_to_one"
)

monthly_trend[
    ["positive_open_invoice_count", "overdue_invoice_count"]
] = monthly_trend[
    ["positive_open_invoice_count", "overdue_invoice_count"]
].fillna(0).astype(int)

save(
    monthly_trend,
    "07_AR_monthly_invoice_count_trend.csv"
)


# ============================================================
# 10. EXCEPTION REGISTER
# ============================================================

print("\nSTEP 9 — AR EXCEPTION ANALYSIS")

exceptions = []


def add_exception(mask, reason, severity):
    subset = ar.loc[mask].copy()

    if subset.empty:
        return

    subset["exception_reason"] = reason
    subset["exception_severity"] = severity
    exceptions.append(subset)


add_exception(
    ar["open_balance_numeric"].isna(),
    "MISSING_OPEN_BALANCE",
    "HIGH"
)

add_exception(
    ar["open_balance_numeric"] < 0,
    "NEGATIVE_OPEN_BALANCE",
    "REVIEW"
)

add_exception(
    ar["invoice_amount_numeric"].isna()
    | ar["applied_amount_numeric"].isna(),
    "MISSING_NUMERIC_VALUE",
    "HIGH"
)

arithmetic_difference = (
    ar["open_balance_numeric"]
    - (
        ar["invoice_amount_numeric"]
        - ar["applied_amount_numeric"]
    )
).abs()

add_exception(
    arithmetic_difference.notna()
    & (arithmetic_difference > 0.01),
    "BALANCE_ARITHMETIC_MISMATCH",
    "HIGH"
)

add_exception(
    ar["invoice_date_parsed"] > ar["due_date_parsed"],
    "INVOICE_DATE_AFTER_DUE_DATE",
    "HIGH"
)

exception_columns = [
    "invoice_id",
    "customer_id",
    "invoice_date_parsed",
    "due_date_parsed",
    "invoice_amount_numeric",
    "applied_amount_numeric",
    "open_balance_numeric",
    "exception_reason",
    "exception_severity"
]

if exceptions:
    exception_df = pd.concat(exceptions, ignore_index=True)
    exception_df = exception_df[exception_columns].drop_duplicates()
else:
    exception_df = pd.DataFrame(columns=exception_columns)

save(
    exception_df,
    "08_AR_qualified_exception_register.csv"
)

balance_profile = pd.DataFrame([
    {
        "balance_position": "POSITIVE_OPEN",
        "invoice_count": len(open_ar)
    },
    {
        "balance_position": "ZERO_BALANCE",
        "invoice_count": len(zero_balance)
    },
    {
        "balance_position": "NEGATIVE_BALANCE",
        "invoice_count": len(negative_balance)
    },
    {
        "balance_position": "MISSING_BALANCE",
        "invoice_count": len(missing_balance)
    }
])

save(
    balance_profile,
    "09_AR_balance_position_profile.csv"
)


# ============================================================
# 11. ANOMALY FLAG INVENTORY
# ============================================================

print("\nSTEP 10 — EXISTING ANOMALY FLAG INVENTORY")

anomaly_names = [
    "QA_23_invoice_anomaly_flags.csv",
    "QA_24_payment_anomaly_flags.csv",
    "QA_25_dispute_anomaly_flags.csv",
    "QA_26_customer_anomaly_flags.csv"
]

anomaly_inventory = []

for name in anomaly_names:
    anomaly_df = load_csv(name, required=False)

    if anomaly_df is not None:
        anomaly_inventory.append({
            "dataset": name,
            "row_count": len(anomaly_df),
            "column_count": len(anomaly_df.columns),
            "permitted_use": "Investigation only",
            "automatic_exclusion": "NO"
        })

anomaly_inventory_df = pd.DataFrame(
    anomaly_inventory,
    columns=[
        "dataset",
        "row_count",
        "column_count",
        "permitted_use",
        "automatic_exclusion"
    ]
)

save(
    anomaly_inventory_df,
    "10_anomaly_flag_inventory.csv"
)


# ============================================================
# 12. POWER BI FACT TABLE
# ============================================================

print("\nSTEP 11 — POWER BI FACT TABLE")

fact = ar.copy()

fact["invoice_date_key"] = (
    fact["invoice_date_parsed"].dt.strftime("%Y%m%d").astype(int)
)

fact["due_date_key"] = (
    fact["due_date_parsed"].dt.strftime("%Y%m%d").astype(int)
)

fact["reporting_cutoff_key"] = int(
    AS_OF_DATE.strftime("%Y%m%d")
)

fact["days_past_due"] = (
    AS_OF_DATE - fact["due_date_parsed"]
).dt.days

fact["balance_position"] = "MISSING_BALANCE"

fact.loc[
    fact["open_balance_numeric"] > 0,
    "balance_position"
] = "POSITIVE_OPEN"

fact.loc[
    fact["open_balance_numeric"] == 0,
    "balance_position"
] = "ZERO_BALANCE"

fact.loc[
    fact["open_balance_numeric"] < 0,
    "balance_position"
] = "NEGATIVE_BALANCE"

fact["aging_bucket"] = "NOT OPEN"

fact.loc[
    fact["open_balance_numeric"] > 0,
    "aging_bucket"
] = "NOT DUE"

fact.loc[
    (fact["open_balance_numeric"] > 0)
    & fact["days_past_due"].between(1, 30),
    "aging_bucket"
] = "01-30 DAYS"

fact.loc[
    (fact["open_balance_numeric"] > 0)
    & fact["days_past_due"].between(31, 60),
    "aging_bucket"
] = "31-60 DAYS"

fact.loc[
    (fact["open_balance_numeric"] > 0)
    & fact["days_past_due"].between(61, 90),
    "aging_bucket"
] = "61-90 DAYS"

fact.loc[
    (fact["open_balance_numeric"] > 0)
    & (fact["days_past_due"] > 90),
    "aging_bucket"
] = "90+ DAYS"

fact["aging_bucket_sort"] = (
    fact["aging_bucket"].map(aging_sort_map)
)

fact["overdue_flag"] = (
    (fact["open_balance_numeric"] > 0)
    & (fact["days_past_due"] > 0)
)

fact["collection_priority"] = (
    fact["aging_bucket"].map(priority_map)
)

fact["collection_priority_sort"] = (
    fact["collection_priority"].map(priority_sort_map)
)

save(
    fact,
    "11_FactAR_Qualified_PowerBI.csv"
)


# ============================================================
# 13. POWER BI RELATIONSHIP REGISTER
# ============================================================

relationships = pd.DataFrame([
    {
        "from_table": "DimCustomer_Qualified",
        "from_column": "customer_id",
        "to_table": "FactAR_Qualified",
        "to_column": "customer_id",
        "cardinality": "ONE TO MANY",
        "cross_filter": "SINGLE",
        "active": "YES"
    },
    {
        "from_table": "DimDate",
        "from_column": "date",
        "to_table": "FactAR_Qualified",
        "to_column": "due_date_parsed",
        "cardinality": "ONE TO MANY",
        "cross_filter": "SINGLE",
        "active": "YES"
    },
    {
        "from_table": "DimDate",
        "from_column": "date",
        "to_table": "FactAR_Qualified",
        "to_column": "invoice_date_parsed",
        "cardinality": "ONE TO MANY",
        "cross_filter": "SINGLE",
        "active": "NO — INACTIVE ALTERNATIVE"
    }
])

save(
    relationships,
    "12_PowerBI_relationship_register.csv"
)


# ============================================================
# 14. POWER BI FIELD DICTIONARY
# ============================================================

field_dictionary = pd.DataFrame([
    ["FactAR_Qualified", "invoice_id", "Text", "Invoice identifier", "Unique row identifier"],
    ["FactAR_Qualified", "customer_id", "Text", "Customer relationship key", "Connect to customer dimension"],
    ["FactAR_Qualified", "invoice_date_parsed", "Date", "Invoice date", "Inactive date relationship"],
    ["FactAR_Qualified", "due_date_parsed", "Date", "Due date", "Active date relationship"],
    ["FactAR_Qualified", "invoice_date_key", "Whole number", "Invoice date key", "YYYYMMDD"],
    ["FactAR_Qualified", "due_date_key", "Whole number", "Due date key", "YYYYMMDD"],
    ["FactAR_Qualified", "invoice_amount_numeric", "Decimal", "Invoice amount", "Do not aggregate across unverified currencies"],
    ["FactAR_Qualified", "applied_amount_numeric", "Decimal", "Applied amount", "Not independently bank-certified cash"],
    ["FactAR_Qualified", "open_balance_numeric", "Decimal", "Invoice-level open balance", "Do not aggregate across unverified currencies"],
    ["FactAR_Qualified", "days_past_due", "Whole number", "Days relative to 2026-06-30", "Fixed reporting cutoff"],
    ["FactAR_Qualified", "aging_bucket", "Text", "Aging category", "Sort by aging_bucket_sort"],
    ["FactAR_Qualified", "aging_bucket_sort", "Whole number", "Aging sort order", "0 to 4"],
    ["FactAR_Qualified", "overdue_flag", "Boolean", "Overdue positive-open invoice", "Not a cash collection measure"],
    ["FactAR_Qualified", "collection_priority", "Text", "Count-based priority", "P1 to P4; not monetary risk"],
    ["DimCustomer_Qualified", "customer_id", "Text", "Customer key", "Unique dimension key"],
    ["DimCustomer_Qualified", "qualified_invoice_count", "Whole number", "Qualified invoice count", "Customer attribute"],
    ["DimDate", "date", "Date", "Calendar date", "Use for due-date and invoice-date analysis"],
    ["DimDate", "date_key", "Whole number", "Calendar date key", "YYYYMMDD"],
    ["DimDate", "year_month", "Text", "Year and month", "Sort by year_month_sort"]
], columns=[
    "table",
    "column",
    "data_type",
    "definition",
    "restriction"
])

save(
    field_dictionary,
    "13_PowerBI_field_dictionary.csv"
)


# ============================================================
# 15. POWER BI READINESS REGISTER
# ============================================================

print("\nSTEP 12 — POWER BI READINESS")

add_readiness(
    "Qualified AR fact",
    "READY",
    "11_FactAR_Qualified_PowerBI.csv",
    "Qualified invoice-level descriptive analysis",
    "6,621 qualified invoices only"
)

add_readiness(
    "Customer dimension",
    "READY",
    "05_DimCustomer_Qualified.csv",
    "Customer-level invoice counts",
    "No additional customer attributes supplied"
)

add_readiness(
    "Date dimension",
    "READY",
    "06_DimDate.csv",
    "Invoice and due-date filtering",
    "Due date active; invoice date inactive"
)

add_readiness(
    "AR aging",
    "READY — COUNT BASED",
    "01_AR_aging_count_summary.csv",
    "Qualified positive-open invoice aging counts",
    "Reporting cutoff 2026-06-30"
)

add_readiness(
    "Collection priority",
    "READY — COUNT BASED",
    "02_AR_collection_priority_queue.csv",
    "Prioritize overdue invoices by aging",
    "Not monetary exposure or verified cash collection"
)

add_readiness(
    "Customer monetary concentration",
    "BLOCKED",
    "AR reconciliation source",
    "No approved cross-currency monetary aggregation",
    "Currency column absent from AR reconciliation export"
)

add_readiness(
    "DSO / DPO / DIO / CCC",
    "BLOCKED",
    "Phase 7.5 KPI eligibility register",
    "None",
    "Financial evidence certification does not permit these KPIs"
)

add_readiness(
    "Operating cash flow",
    "BLOCKED",
    "Phase 7.5 KPI eligibility register",
    "None",
    "Bank and payment evidence not certified"
)

add_readiness(
    "AP invoice-level analysis",
    "BLOCKED",
    "AP source export",
    "Summary-level descriptive reporting only",
    "Raw 800-row invoice-level export not supplied to Phase 8"
)

add_readiness(
    "Anomaly investigation",
    "READY — INVESTIGATION ONLY",
    "10_anomaly_flag_inventory.csv",
    "Exception investigation",
    "Flags are not automatic exclusions"
)

readiness_df = pd.DataFrame(readiness)

save(
    readiness_df,
    "14_PowerBI_readiness_register.csv"
)


# ============================================================
# 16. FINAL VALIDATION
# ============================================================

print("\nSTEP 13 — FINAL VALIDATION")

open_count = len(open_ar)
overdue_count = int(open_ar["overdue_flag"].sum())

p1_count = int(
    open_ar["collection_priority"].eq("P1").sum()
)

bucket_counts = (
    aging_summary.set_index("aging_bucket")["invoice_count"].to_dict()
)

bucket_reconciliation = (
    sum(bucket_counts.values()) == open_count
)

bucket_benchmark_pass = all(
    int(bucket_counts.get(bucket, 0)) == expected
    for bucket, expected in EXPECTED_BUCKETS.items()
)

overdue_ids = set(
    open_ar.loc[open_ar["overdue_flag"], "invoice_id"].dropna()
)

queue_ids = set(
    collection_queue["invoice_id"].dropna()
)

customer_keys = set(customer_dimension["customer_id"].dropna())
fact_customer_keys = set(fact["customer_id"].dropna())

date_keys = set(date_dimension["date_key"])
fact_invoice_date_keys = set(fact["invoice_date_key"])
fact_due_date_keys = set(fact["due_date_key"])

checks = [
    (
        "QUALIFIED_AR_ROWS",
        len(ar),
        EXPECTED_AR,
        len(ar) == EXPECTED_AR,
        "Qualified AR source population"
    ),
    (
        "POSITIVE_OPEN_INVOICE_COUNT",
        open_count,
        EXPECTED_OPEN,
        open_count == EXPECTED_OPEN,
        "Independently reproduced positive-open population"
    ),
    (
        "OVERDUE_INVOICE_COUNT",
        overdue_count,
        EXPECTED_OVERDUE,
        overdue_count == EXPECTED_OVERDUE,
        "Positive-open invoices overdue at 2026-06-30"
    ),
    (
        "P1_COLLECTION_QUEUE_COUNT",
        p1_count,
        EXPECTED_P1,
        p1_count == EXPECTED_P1,
        "90+ days overdue positive-open invoices"
    ),
    (
        "AGING_BUCKET_RECONCILIATION",
        sum(bucket_counts.values()),
        open_count,
        bucket_reconciliation,
        "All positive-open invoices assigned to exactly one bucket"
    ),
    (
        "AGING_BUCKET_BENCHMARKS",
        json.dumps(bucket_counts, sort_keys=True),
        json.dumps(EXPECTED_BUCKETS, sort_keys=True),
        bucket_benchmark_pass,
        "Invoice counts independently reproduced by bucket"
    ),
    (
        "CUSTOMER_DIMENSION_UNIQUENESS",
        customer_dimension["customer_id"].nunique(),
        len(customer_dimension),
        customer_dimension["customer_id"].nunique() == len(customer_dimension),
        "One row per customer"
    ),
    (
        "CUSTOMER_DIMENSION_ROW_COUNT",
        len(customer_dimension),
        300,
        len(customer_dimension) == 300,
        "Qualified customer population"
    ),
    (
        "FACT_INVOICE_ID_UNIQUENESS",
        fact["invoice_id"].nunique(),
        len(fact),
        fact["invoice_id"].nunique() == len(fact),
        "One row per qualified invoice"
    ),
    (
        "CUSTOMER_FOREIGN_KEY_COVERAGE",
        len(fact_customer_keys - customer_keys),
        0,
        len(fact_customer_keys - customer_keys) == 0,
        "Every fact customer must exist in customer dimension"
    ),
    (
        "DATE_DIMENSION_UNIQUENESS",
        date_dimension["date"].nunique(),
        len(date_dimension),
        date_dimension["date"].nunique() == len(date_dimension),
        "One row per calendar date"
    ),
    (
        "INVOICE_DATE_KEY_COVERAGE",
        len(fact_invoice_date_keys - date_keys),
        0,
        len(fact_invoice_date_keys - date_keys) == 0,
        "Every invoice date must exist in date dimension"
    ),
    (
        "DUE_DATE_KEY_COVERAGE",
        len(fact_due_date_keys - date_keys),
        0,
        len(fact_due_date_keys - date_keys) == 0,
        "Every due date must exist in date dimension"
    ),
    (
        "COLLECTION_QUEUE_ROW_COUNT",
        len(collection_queue),
        EXPECTED_OVERDUE,
        len(collection_queue) == EXPECTED_OVERDUE,
        "Queue contains all overdue positive-open invoices"
    ),
    (
        "COLLECTION_QUEUE_ID_MATCH",
        len(overdue_ids.symmetric_difference(queue_ids)),
        0,
        overdue_ids == queue_ids,
        "Queue invoice IDs exactly match overdue fact population"
    ),
    (
        "QUALIFIED_DATE_COMPLETENESS",
        int(ar[["invoice_date_parsed", "due_date_parsed"]].isna().sum().sum()),
        0,
        not ar[["invoice_date_parsed", "due_date_parsed"]].isna().any().any(),
        "No missing parsed dates in qualified population"
    ),
    (
        "BALANCE_PROFILE_RECONCILIATION",
        len(open_ar) + len(zero_balance) + len(negative_balance) + len(missing_balance),
        len(ar),
        (
            len(open_ar) + len(zero_balance)
            + len(negative_balance) + len(missing_balance)
        ) == len(ar),
        "Balance categories reconcile to qualified fact population"
    )
]

for check, actual, expected, passed, note in checks:
    add_qa(
        check,
        actual,
        expected,
        status_from(passed),
        note
    )

qa_df = pd.DataFrame(qa)

save(
    qa_df,
    "15_phase_8_3_validation_report.csv"
)


# ============================================================
# 17. DATASET REGISTER
# ============================================================

print("\nSTEP 14 — DATASET REGISTER")

dataset_definitions = [
    ("01_AR_aging_count_summary.csv", "Qualified positive-open AR aging counts", "Count-based reporting"),
    ("02_AR_collection_priority_queue.csv", "Overdue invoice collection queue", "Count-based operational prioritization"),
    ("03_AR_customer_priority_count_analysis.csv", "Customer-level overdue invoice counts", "Count-based customer prioritization"),
    ("04_AR_top_20_customer_priority.csv", "Top 20 customers by count-based priority", "Investigation and prioritization"),
    ("05_DimCustomer_Qualified.csv", "Qualified customer dimension", "Power BI dimension"),
    ("06_DimDate.csv", "Calendar date dimension", "Power BI dimension"),
    ("07_AR_monthly_invoice_count_trend.csv", "Monthly qualified invoice counts", "Descriptive trend analysis"),
    ("08_AR_qualified_exception_register.csv", "Qualified AR exception records", "Investigation only"),
    ("09_AR_balance_position_profile.csv", "AR balance classification counts", "Data quality profile"),
    ("10_anomaly_flag_inventory.csv", "Existing anomaly file inventory", "Investigation only"),
    ("11_FactAR_Qualified_PowerBI.csv", "Qualified invoice-level AR fact", "Power BI fact table"),
    ("12_PowerBI_relationship_register.csv", "Power BI relationship definitions", "Model configuration"),
    ("13_PowerBI_field_dictionary.csv", "Power BI field definitions", "Model documentation"),
    ("14_PowerBI_readiness_register.csv", "Power BI readiness and restrictions", "Governance"),
    ("15_phase_8_3_validation_report.csv", "Phase 8.3 validation results", "Quality certification")
]

dataset_register = []

for filename, description, permitted_use in dataset_definitions:
    path = OUTPUT / filename

    dataset_register.append({
        "filename": filename,
        "description": description,
        "row_count": len(pd.read_csv(path, encoding="utf-8-sig")),
        "file_exists": path.exists(),
        "permitted_use": permitted_use
    })

dataset_register_df = pd.DataFrame(dataset_register)

save(
    dataset_register_df,
    "17_phase_8_3_dataset_register.csv"
)


# ============================================================
# 18. FINAL RUN SUMMARY
# ============================================================

review_count = int(
    qa_df["status"].eq("REVIEW").sum()
)

validation_status = (
    "PASS" if review_count == 0 else "REVIEW"
)

summary = {
    "phase": "8.3 FINAL",
    "run_timestamp": RUN_TIME,
    "reporting_cutoff": str(AS_OF_DATE.date()),

    "qualified_ar_rows": len(ar),
    "positive_open_invoice_count": open_count,
    "overdue_invoice_count": overdue_count,
    "p1_collection_queue_count": p1_count,

    "customer_count": len(customer_dimension),
    "customers_with_positive_open_ar": len(customer_summary),

    "collection_queue_rows": len(collection_queue),
    "exception_rows": len(exception_df),

    "aging_bucket_invoice_counts": {
        str(k): int(v) for k, v in bucket_counts.items()
    },

    "currency_aggregation": "BLOCKED — currency field absent",
    "monetary_concentration": "NOT CALCULATED",
    "dso_dpo_dio_ccc": "BLOCKED",
    "operating_cash_flow": "BLOCKED",

    "validation_review_count": review_count,
    "validation_status": validation_status,

    "important_restrictions": [
        "Only qualified AR records used for date-dependent analysis",
        "Reporting cutoff fixed at 2026-06-30",
        "No unverified currency aggregation",
        "No DSO, DPO, DIO or CCC",
        "No operating cash flow",
        "No bank settlement inference",
        "Anomaly flags do not automatically exclude records",
        "Customer priority is count-based, not monetary risk scoring",
        "Applied amounts are not independently bank-certified cash",
        "AP invoice-level analysis remains blocked without raw invoice export"
    ]
}

with open(
    OUTPUT / "16_phase_8_3_run_summary.json",
    "w",
    encoding="utf-8"
) as f:
    json.dump(summary, f, indent=4)

print("\n" + "=" * 70)
print("CASHFLOW IQ — PHASE 8.3 FINAL RESULT")
print("=" * 70)

print(json.dumps(summary, indent=4))

print("\nVALIDATION REPORT")
print(qa_df.to_string(index=False))

print("\nOUTPUT:", OUTPUT)

if review_count == 0:
    print("\nPHASE 8.3 VALIDATION PASSED.")
else:
    print("\nPHASE 8.3 REQUIRES REVIEW.")

print("=" * 70)

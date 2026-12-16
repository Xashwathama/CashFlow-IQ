
from pathlib import Path
from datetime import datetime
import pandas as pd
import json
import re
import sys

# ============================================================
# CASHFLOW IQ — PHASE 8.2
# COMPLETE REPLACEMENT — DATE PARSING + DATASET PREPARATION
# ============================================================

# Resolve paths from this script's actual location.
SCRIPT_DIR = Path(__file__).resolve().parent
BASE = SCRIPT_DIR.parent

INPUT = BASE / "03_phase_8_input"
OUTPUT = BASE / "05_phase_8_2_outputs"

OUTPUT.mkdir(parents=True, exist_ok=True)

RUN_TIME = datetime.now().isoformat(timespec="seconds")

print("=" * 65)
print("CASHFLOW IQ — PHASE 8.2")
print("=" * 65)
print("Script:", Path(__file__).resolve())
print("Project:", BASE)
print("Input:", INPUT)
print("Output:", OUTPUT)

if not INPUT.exists():
    raise FileNotFoundError(
        f"Phase 8 input folder not found: {INPUT}"
    )

# ============================================================
# 1. HELPERS
# ============================================================

def load_csv(name, required=True):

    path = INPUT / name

    if not path.exists():

        if required:
            raise FileNotFoundError(
                f"Required input missing: {path}"
            )

        print("OPTIONAL FILE NOT FOUND:", name)
        return None

    return pd.read_csv(
        path,
        dtype="string",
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


def numeric(series):

    return pd.to_numeric(
        series.astype("string")
        .str.strip()
        .str.replace(",", "", regex=False),
        errors="coerce"
    )


def parse_date_series(series):
    """
    Supports two explicitly defined formats:

    1. YYYY-MM-DD
    2. DD-MM-YYYY

    No dayfirst inference.
    No ambiguous automatic date interpretation.
    Original source column remains unchanged.
    """

    raw = (
        series.astype("string")
        .str.strip()
        .replace("", pd.NA)
    )

    result = pd.Series(
        pd.NaT,
        index=series.index,
        dtype="datetime64[ns]"
    )

    iso_mask = raw.str.fullmatch(
        r"\d{4}-\d{2}-\d{2}",
        na=False
    )

    dmy_mask = raw.str.fullmatch(
        r"\d{2}-\d{2}-\d{4}",
        na=False
    )

    if iso_mask.any():

        result.loc[iso_mask] = pd.to_datetime(
            raw.loc[iso_mask],
            format="%Y-%m-%d",
            errors="coerce"
        )

    if dmy_mask.any():

        result.loc[dmy_mask] = pd.to_datetime(
            raw.loc[dmy_mask],
            format="%d-%m-%Y",
            errors="coerce"
        )

    return result


def add_qa(check, actual, expected, status, note):

    qa.append({
        "check": check,
        "actual": actual,
        "expected": expected,
        "status": status,
        "note": note
    })


def add_register(
    name,
    rows,
    grain,
    permitted_use,
    restriction
):

    register.append({
        "dataset": name,
        "rows": rows,
        "grain": grain,
        "permitted_use": permitted_use,
        "restriction": restriction
    })


qa = []
register = []

# ============================================================
# 2. LOAD EXACT AR RECONCILIATION SOURCE
# ============================================================

print("\nSTEP 1 — LOADING AR RECONCILIATION")

ar = load_csv("02_ar_invoice_reconciliation.csv")

required_ar_columns = [
    "invoice_id",
    "customer_id",
    "invoice_date",
    "due_date",
    "invoice_amount",
    "applied_amount",
    "open_balance",
    "ar_qualification"
]

missing_columns = [
    col for col in required_ar_columns
    if col not in ar.columns
]

if missing_columns:

    raise ValueError(
        f"Missing required AR columns: {missing_columns}"
    )

# Normalize source date strings for parsing only.
# Original columns remain unchanged.

ar["invoice_date_parsed"] = parse_date_series(
    ar["invoice_date"]
)

ar["due_date_parsed"] = parse_date_series(
    ar["due_date"]
)

# Numeric columns

for col in [
    "invoice_amount",
    "applied_amount",
    "open_balance"
]:

    ar[col + "_numeric"] = numeric(ar[col])


# Qualification normalization

ar["ar_qualification_normalized"] = (
    ar["ar_qualification"]
    .astype("string")
    .str.strip()
    .str.upper()
)

# ============================================================
# 3. DATE PARSING DIAGNOSTICS
# ============================================================

print("\nSTEP 2 — DATE PARSING DIAGNOSTICS")

def source_date_count(series):

    return int(
        series.astype("string")
        .str.strip()
        .replace("", pd.NA)
        .notna()
        .sum()
    )


invoice_source_count = source_date_count(
    ar["invoice_date"]
)

due_source_count = source_date_count(
    ar["due_date"]
)

invoice_parsed_count = int(
    ar["invoice_date_parsed"].notna().sum()
)

due_parsed_count = int(
    ar["due_date_parsed"].notna().sum()
)

print(
    "Invoice date source values:",
    invoice_source_count
)

print(
    "Invoice dates parsed:",
    invoice_parsed_count
)

print(
    "Due date source values:",
    due_source_count
)

print(
    "Due dates parsed:",
    due_parsed_count
)

# Qualified population

qualified_mask = (
    ar["ar_qualification_normalized"].eq("QUALIFIED")
)

qualified_date_check = ar.loc[
    qualified_mask,
    [
        "invoice_date_parsed",
        "due_date_parsed"
    ]
]

qualified_both_dates_count = int(
    qualified_date_check.notna()
    .all(axis=1)
    .sum()
)

print(
    "Qualified records with both dates:",
    qualified_both_dates_count
)

# Date QA checks

add_qa(
    "AR_INVOICE_DATE_PARSE",
    invoice_parsed_count,
    invoice_source_count,
    "PASS" if invoice_parsed_count == invoice_source_count else "REVIEW",
    "All non-empty invoice dates must parse"
)

add_qa(
    "AR_DUE_DATE_PARSE",
    due_parsed_count,
    due_source_count,
    "PASS" if due_parsed_count == due_source_count else "REVIEW",
    "All non-empty due dates must parse"
)

add_qa(
    "AR_QUALIFIED_DATE_COMPLETENESS",
    qualified_both_dates_count,
    6621,
    "PASS" if qualified_both_dates_count == 6621 else "REVIEW",
    "Every qualified invoice must have both parsed dates"
)

# Explicit expected source checks

add_qa(
    "AR_INVOICE_DATE_SOURCE_COUNT",
    invoice_source_count,
    12327,
    "PASS" if invoice_source_count == 12327 else "REVIEW",
    "Previously observed non-empty invoice-date population"
)

add_qa(
    "AR_DUE_DATE_SOURCE_COUNT",
    due_source_count,
    30965,
    "PASS" if due_source_count == 30965 else "REVIEW",
    "Previously observed non-empty due-date population"
)

# ============================================================
# 4. SAVE TYPED AR RECONCILIATION
# ============================================================

print("\nSTEP 3 — SAVING AR DATASETS")

save(
    ar,
    "01_AR_invoice_reconciliation_typed.csv"
)

# Qualification profile

qualification_profile = (
    ar.groupby(
        "ar_qualification_normalized",
        dropna=False
    )
    .agg(
        invoice_count=("invoice_id", "size"),
        distinct_invoice_count=("invoice_id", "nunique")
    )
    .reset_index()
)

save(
    qualification_profile,
    "02_AR_qualification_profile.csv"
)

# Qualified-only dataset

qualified = ar.loc[
    qualified_mask
].copy()

save(
    qualified,
    "03_AR_qualified_only.csv"
)

# Restricted dataset

restricted = ar.loc[
    ~qualified_mask
].copy()

save(
    restricted,
    "04_AR_restricted_records.csv"
)

# ============================================================
# 5. AR BALANCE ARITHMETIC QA
# ============================================================

print("\nSTEP 4 — AR BALANCE ARITHMETIC QA")

ar["balance_recalculation"] = (
    ar["invoice_amount_numeric"]
    - ar["applied_amount_numeric"]
)

ar["balance_difference"] = (
    ar["open_balance_numeric"]
    - ar["balance_recalculation"]
)

ar["balance_difference_abs"] = (
    ar["balance_difference"].abs()
)

ar["balance_check"] = "NOT TESTABLE"

valid_balance = (
    ar["invoice_amount_numeric"].notna()
    & ar["applied_amount_numeric"].notna()
    & ar["open_balance_numeric"].notna()
)

ar.loc[
    valid_balance,
    "balance_check"
] = "PASS"

ar.loc[
    valid_balance
    & (ar["balance_difference_abs"] > 0.01),
    "balance_check"
] = "REVIEW"

balance_qa = (
    ar.groupby(
        [
            "ar_qualification_normalized",
            "balance_check"
        ],
        dropna=False
    )
    .size()
    .reset_index(name="record_count")
)

save(
    balance_qa,
    "05_AR_balance_arithmetic_QA.csv"
)

# ============================================================
# 6. AR STRUCTURAL VALIDATION
# ============================================================

print("\nSTEP 5 — AR STRUCTURAL VALIDATION")

add_qa(
    "AR_SOURCE_ROW_COUNT",
    len(ar),
    30965,
    "PASS" if len(ar) == 30965 else "REVIEW",
    "Exact AR reconciliation export"
)

add_qa(
    "AR_UNIQUE_INVOICE_ID",
    int(ar["invoice_id"].nunique()),
    30965,
    "PASS" if ar["invoice_id"].nunique() == 30965 else "REVIEW",
    "Invoice ID is the row-level identifier"
)

add_qa(
    "AR_QUALIFIED_COUNT",
    len(qualified),
    6621,
    "PASS" if len(qualified) == 6621 else "REVIEW",
    "Exact QUALIFIED classification only"
)

add_qa(
    "AR_RESTRICTED_COUNT",
    len(restricted),
    24344,
    "PASS" if len(restricted) == 24344 else "REVIEW",
    "All non-qualified classifications retained"
)

qualification_total = int(
    qualification_profile["invoice_count"].sum()
)

add_qa(
    "AR_QUALIFICATION_TOTAL",
    qualification_total,
    len(ar),
    "PASS" if qualification_total == len(ar) else "REVIEW",
    "Qualification groups reconcile to source population"
)

# Check qualified invoice IDs

qualified_unique_ids = int(
    qualified["invoice_id"].nunique()
)

add_qa(
    "AR_QUALIFIED_UNIQUE_INVOICE_ID",
    qualified_unique_ids,
    6621,
    "PASS" if qualified_unique_ids == 6621 else "REVIEW",
    "Qualified dataset must contain unique invoice IDs"
)

# ============================================================
# 7. CUSTOMER DATASETS
# ============================================================

print("\nSTEP 6 — CUSTOMER DATASETS")

customer_files = [
    (
        "05_customer_ar_concentration.csv",
        "06_customer_AR_concentration.csv",
        "Customer-level open AR concentration",
        "Do not add to top-20 exposure or invoice fact"
    ),
    (
        "06_top_20_customer_exposure.csv",
        "07_top_20_customer_exposure.csv",
        "Top 20 customer exposure subset",
        "Overlaps customer concentration; do not add totals"
    ),
    (
        "07_customer_behavior_and_exposure.csv",
        "08_customer_behavior_and_exposure.csv",
        "One row per customer",
        "Payment amounts are operational records, not bank-certified receipts"
    ),
    (
        "08_customer_segment_summary.csv",
        "09_customer_segment_summary.csv",
        "One row per customer segment",
        "Summary grain; do not join to invoice rows as a fact table"
    )
]

for source, destination, grain, restriction in customer_files:

    df = load_csv(source, required=False)

    if df is not None:

        save(df, destination)

        add_register(
            destination,
            len(df),
            grain,
            "Descriptive customer analysis",
            restriction
        )

# ============================================================
# 8. PAYMENT AND COLLECTION DATASETS
# ============================================================

print("\nSTEP 7 — PAYMENT AND COLLECTION DATASETS")

operational_files = [
    (
        "09_monthly_payment_trend.csv",
        "10_monthly_payment_trend.csv",
        "Month",
        "Descriptive operational payment trend only"
    ),
    (
        "10_unapplied_payment_summary.csv",
        "11_unapplied_payment_summary.csv",
        "One summary row",
        "Unapplied operational payment analysis; not bank settlement"
    ),
    (
        "11_remittance_quality_summary.csv",
        "12_remittance_quality_summary.csv",
        "Remittance quality category",
        "Descriptive remittance quality only"
    ),
    (
        "12_monthly_application_summary.csv",
        "13_monthly_application_summary.csv",
        "Month",
        "Application activity; not bank-confirmed cash receipts"
    ),
    (
        "13_payment_allocation_summary.csv",
        "14_payment_allocation_summary.csv",
        "One row per operational payment ID",
        "Not the 300-row FLI payment ledger"
    ),
    (
        "14_collection_outcome_summary.csv",
        "15_collection_outcome_summary.csv",
        "Activity type and outcome",
        "Collection activity analysis"
    ),
    (
        "15_collection_analyst_activity.csv",
        "16_collection_analyst_activity.csv",
        "One row per analyst",
        "Operational activity analysis"
    ),
    (
        "16_promise_to_pay_summary.csv",
        "17_promise_to_pay_summary.csv",
        "Promise status",
        "Promise tracking; not proof of payment"
    ),
    (
        "17_dispute_reason_analysis.csv",
        "18_dispute_reason_analysis.csv",
        "Dispute reason",
        "Descriptive dispute analysis"
    ),
    (
        "18_dispute_status_analysis.csv",
        "19_dispute_status_analysis.csv",
        "Dispute status",
        "Descriptive dispute analysis"
    ),
    (
        "19_dispute_resolution_summary.csv",
        "20_dispute_resolution_summary.csv",
        "One summary row",
        "Missing resolution dates remain unresolved"
    )
]

for source, destination, grain, restriction in operational_files:

    df = load_csv(source, required=False)

    if df is not None:

        save(df, destination)

        add_register(
            destination,
            len(df),
            grain,
            "Operational collections and dispute analysis",
            restriction
        )

# ============================================================
# 9. AP SUMMARY DATASETS
# ============================================================

print("\nSTEP 8 — AP SUMMARY DATASETS")

ap_files = [
    (
        "20_ap_currency_status_summary.csv",
        "21_AP_currency_status_summary.csv",
        "Currency + invoice status",
        "Gross invoice face value only; do not combine currencies"
    ),
    (
        "21_ap_vendor_summary.csv",
        "22_AP_vendor_summary.csv",
        "Vendor + currency + status",
        "Gross invoice face value only; summary grain"
    ),
    (
        "22_ap_payment_timing_by_currency.csv",
        "23_AP_payment_timing_by_currency.csv",
        "Currency",
        "Descriptive timing only; not DPO or cash payment evidence"
    )
]

for source, destination, grain, restriction in ap_files:

    df = load_csv(source, required=False)

    if df is not None:

        save(df, destination)

        add_register(
            destination,
            len(df),
            grain,
            "AP descriptive reporting",
            restriction
        )

# Optional raw AP invoice-level file

raw_ap = load_csv(
    "ap_supplementary_raw.csv",
    required=False
)

if raw_ap is None:

    add_qa(
        "RAW_AP_INVOICE_LEVEL_EXPORT",
        "NOT PRESENT",
        "800 invoice rows",
        "LIMITATION",
        "Current AP exports are summaries, not original invoice-level data"
    )

else:

    save(
        raw_ap,
        "24_AP_invoice_level_raw.csv"
    )

    add_register(
        "24_AP_invoice_level_raw.csv",
        len(raw_ap),
        "One row per AP invoice",
        "Invoice-level AP status analysis",
        "Partial gross value is not actual outstanding liability"
    )

# ============================================================
# 10. ANOMALY FLAGS
# ============================================================

print("\nSTEP 9 — ANOMALY FLAGS")

anomaly_files = [
    "23_invoice_anomaly_flags.csv",
    "24_payment_anomaly_flags.csv",
    "25_dispute_anomaly_flags.csv",
    "26_customer_anomaly_flags.csv"
]

for name in anomaly_files:

    df = load_csv(name, required=False)

    if df is not None:

        destination = "QA_" + name

        save(df, destination)

        add_register(
            destination,
            len(df),
            "Anomaly-flagged records",
            "Investigation and exception review",
            "A flag does not automatically mean exclusion or invalidity"
        )

# ============================================================
# 11. DATASET REGISTER
# ============================================================

print("\nSTEP 10 — DATASET REGISTER")

add_register(
    "01_AR_invoice_reconciliation_typed.csv",
    len(ar),
    "One row per invoice",
    "Full AR structural and reconciliation analysis",
    "Date-dependent analysis restricted to qualified records"
)

add_register(
    "02_AR_qualification_profile.csv",
    len(qualification_profile),
    "One row per qualification category",
    "AR population quality profile",
    "Not an invoice-level fact table"
)

add_register(
    "03_AR_qualified_only.csv",
    len(qualified),
    "One row per qualified invoice",
    "Qualified AR date analysis",
    "Not the total company AR population"
)

add_register(
    "04_AR_restricted_records.csv",
    len(restricted),
    "One row per non-qualified invoice",
    "Exception investigation",
    "Do not use for qualified date-dependent analysis"
)

add_register(
    "05_AR_balance_arithmetic_QA.csv",
    len(balance_qa),
    "Qualification + arithmetic check",
    "Invoice balance arithmetic QA",
    "Not evidence of bank settlement or cash receipt"
)

# ============================================================
# 12. SAVE QA AND REGISTER
# ============================================================

qa_df = pd.DataFrame(qa)
register_df = pd.DataFrame(register)

save(
    register_df,
    "24_phase_8_2_dataset_register.csv"
)

save(
    qa_df,
    "25_phase_8_2_validation_report.csv"
)

# ============================================================
# 13. FINAL RUN SUMMARY
# ============================================================

date_qa_pass = (
    invoice_parsed_count == invoice_source_count
    and due_parsed_count == due_source_count
    and qualified_both_dates_count == 6621
)

all_qa_pass = bool(
    qa_df.loc[
        qa_df["status"].isin(["REVIEW"]),
        "status"
    ].empty
)

summary = {
    "phase": "8.2",
    "run_timestamp": RUN_TIME,
    "script_path": str(Path(__file__).resolve()),
    "input_folder": str(INPUT),
    "output_folder": str(OUTPUT),

    "ar_source_rows": len(ar),
    "ar_qualified_rows": len(qualified),
    "ar_restricted_rows": len(restricted),
    "ar_unique_invoice_ids": int(ar["invoice_id"].nunique()),
    "qualification_categories": int(
        qualification_profile[
            "ar_qualification_normalized"
        ].nunique()
    ),

    "invoice_date_source_count": invoice_source_count,
    "invoice_date_parsed_count": invoice_parsed_count,

    "due_date_source_count": due_source_count,
    "due_date_parsed_count": due_parsed_count,

    "qualified_records_with_both_dates": (
        qualified_both_dates_count
    ),

    "date_parsing_status": (
        "PASS" if date_qa_pass else "REVIEW"
    ),

    "overall_qa_status": (
        "PASS" if all_qa_pass else "REVIEW"
    ),

    "important_restrictions": [
        "No DSO, DPO, DIO or CCC calculation",
        "No operating cash flow calculation",
        "No cross-currency aggregation",
        "No bank settlement inference",
        "No automatic deletion of anomaly flags",
        "Customer and invoice grains remain separate",
        "AP summary data is not treated as invoice-level data",
        "Operational payment data is not bank-certified cash"
    ]
}

with open(
    OUTPUT / "26_phase_8_2_run_summary.json",
    "w",
    encoding="utf-8"
) as f:

    json.dump(
        summary,
        f,
        indent=4
    )

# ============================================================
# 14. FINAL CONSOLE REPORT
# ============================================================

print("\n" + "=" * 65)
print("CASHFLOW IQ — PHASE 8.2 FINAL REPORT")
print("=" * 65)

print("\nDATE PARSING:")
print("Invoice dates:", invoice_parsed_count, "/", invoice_source_count)
print("Due dates:", due_parsed_count, "/", due_source_count)

print(
    "Qualified invoices with both dates:",
    qualified_both_dates_count,
    "/ 6621"
)

print("\nAR POPULATION:")
print("Source rows:", len(ar))
print("Qualified:", len(qualified))
print("Restricted:", len(restricted))
print("Unique invoice IDs:", ar["invoice_id"].nunique())

print("\nQA RESULTS:")
print(qa_df.to_string(index=False))

print("\nOVERALL QA:", summary["overall_qa_status"])
print("DATE QA:", summary["date_parsing_status"])

print("\nOUTPUT FOLDER:")
print(OUTPUT)

print("\n" + "=" * 65)

if not date_qa_pass:
    print("WARNING: DATE PARSING DID NOT PASS.")
    print("Do not proceed to date-dependent AR analysis.")

if not all_qa_pass:
    print("WARNING: One or more validation checks need review.")

if date_qa_pass and all_qa_pass:
    print("PHASE 8.2 VALIDATION PASSED.")

print("=" * 65)

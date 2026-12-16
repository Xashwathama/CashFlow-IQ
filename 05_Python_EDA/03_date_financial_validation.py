
import pandas as pd
import numpy as np
from pathlib import Path

# ============================================================
# CASHFLOW IQ — PHASE 3
# DATE HANDLING & FINANCIAL DATA VALIDATION
# ============================================================

# 1. PROJECT PATHS
PROJECT_DIR = Path(__file__).resolve().parent

DATA_DIR = PROJECT_DIR / "02_Loaded_Data"
OUTPUT_DIR = PROJECT_DIR / "04_outputs" / "phase_3_validation"

OUTPUT_DIR.mkdir(parents=True, exist_ok=True)

# 2. LOAD DATASETS
csv_files = sorted(DATA_DIR.glob("*.csv"))

if not csv_files:
    raise FileNotFoundError(
        f"No CSV files found in {DATA_DIR}. "
        "Run the database loading script first."
    )

datasets = {
    file.stem: pd.read_csv(file)
    for file in csv_files
}

print("=" * 65)
print("CASHFLOW IQ — PHASE 3 VALIDATION")
print("=" * 65)
print(f"Datasets loaded: {len(datasets)}")


# ============================================================
# 3. HELPER FUNCTIONS
# ============================================================

date_profiles = []
date_sequence_checks = []
financial_flags = []
financial_outliers = []
business_checks = []


def add_business_check(dataset, check_name, count, detail):
    business_checks.append({
        "dataset": dataset,
        "check": check_name,
        "affected_rows": int(count),
        "detail": detail
    })


def find_column(df, possible_names):
    """Find the first matching column name."""
    for name in possible_names:
        if name in df.columns:
            return name
    return None


def numeric_series(df, column):
    """Convert a column to numeric for analysis only."""
    return pd.to_numeric(df[column], errors="coerce")


# ============================================================
# 4. DATE CONVERSION & DATE PROFILING
# ============================================================

print("\nPHASE 1: DATE HANDLING")

for name, df in datasets.items():

    for col in df.columns:

        # Identify date columns by their column names.
        if "date" not in col.lower():
            continue

        original_non_null = df[col].notna()

        # Parse dates without changing the original CSV files.
        parsed_dates = pd.to_datetime(
            df[col],
            errors="coerce"
        )

        invalid_count = int(
            (original_non_null & parsed_dates.isna()).sum()
        )

        missing_count = int(df[col].isna().sum())

        valid_dates = parsed_dates.dropna()

        date_profiles.append({
            "dataset": name,
            "column": col,
            "total_rows": len(df),
            "valid_dates": int(parsed_dates.notna().sum()),
            "missing_dates": missing_count,
            "invalid_dates": invalid_count,
            "minimum_date": (
                valid_dates.min() if not valid_dates.empty else None
            ),
            "maximum_date": (
                valid_dates.max() if not valid_dates.empty else None
            )
        })

        # Replace the in-memory column with parsed datetime values.
        # The original CSV remains untouched.
        df[col] = parsed_dates

        if invalid_count > 0:
            add_business_check(
                name,
                f"Invalid date values in {col}",
                invalid_count,
                "Non-null source values that could not be parsed"
            )

print("Date conversion completed.")


# ============================================================
# 5. DATE SEQUENCE VALIDATION
# ============================================================

print("\nPHASE 2: DATE SEQUENCE CHECKS")

date_pairs = [
    ("invoice_date", "due_date"),
    ("issue_date", "due_date"),
    ("bill_date", "due_date"),
    ("start_date", "end_date")
]

for name, df in datasets.items():

    for start_col, end_col in date_pairs:

        if start_col not in df.columns or end_col not in df.columns:
            continue

        valid_pair = (
            df[start_col].notna()
            & df[end_col].notna()
        )

        invalid_sequence = (
            valid_pair
            & (df[start_col] > df[end_col])
        )

        count = int(invalid_sequence.sum())

        date_sequence_checks.append({
            "dataset": name,
            "start_date_column": start_col,
            "end_date_column": end_col,
            "valid_date_pairs": int(valid_pair.sum()),
            "invalid_sequences": count
        })

        add_business_check(
            name,
            f"{start_col} occurs after {end_col}",
            count,
            "Records where the start date is later than the end date"
        )

print("Date sequence checks completed.")


# ============================================================
# 6. FINANCIAL VALUE VALIDATION
# ============================================================

print("\nPHASE 3: FINANCIAL VALUE CHECKS")

financial_keywords = [
    "amount",
    "balance",
    "fee",
    "invoiced",
    "applied",
    "outstanding",
    "adjustment",
    "transaction"
]

excluded_keywords = [
    "_id",
    "count",
    "days",
    "percentage",
    "rate"
]

for name, df in datasets.items():

    for col in df.columns:

        col_lower = col.lower()

        is_financial = any(
            keyword in col_lower
            for keyword in financial_keywords
        )

        is_excluded = any(
            keyword in col_lower
            for keyword in excluded_keywords
        )

        if not is_financial or is_excluded:
            continue

        values = numeric_series(df, col).dropna()

        if values.empty:
            continue

        negative_count = int((values < 0).sum())
        zero_count = int((values == 0).sum())
        positive_count = int((values > 0).sum())

        financial_flags.append({
            "dataset": name,
            "column": col,
            "non_null_values": len(values),
            "negative_count": negative_count,
            "zero_count": zero_count,
            "positive_count": positive_count,
            "minimum": values.min(),
            "maximum": values.max()
        })

        if negative_count > 0:
            add_business_check(
                name,
                f"Negative values in {col}",
                negative_count,
                "Requires business/accounting interpretation"
            )

        # IQR-based statistical outlier detection.
        # These are candidates for investigation, not errors.

        if len(values) >= 4:

            q1 = values.quantile(0.25)
            q3 = values.quantile(0.75)
            iqr = q3 - q1

            lower_bound = q1 - 1.5 * iqr
            upper_bound = q3 + 1.5 * iqr

            outlier_mask = (
                (values < lower_bound)
                | (values > upper_bound)
            )

            financial_outliers.append({
                "dataset": name,
                "column": col,
                "q1": q1,
                "q3": q3,
                "iqr": iqr,
                "lower_bound": lower_bound,
                "upper_bound": upper_bound,
                "outlier_count": int(outlier_mask.sum())
            })

print("Financial value checks completed.")


# ============================================================
# 7. AP PAID DATE VS PAYMENT STATUS
# ============================================================

print("\nPHASE 4: AP PAYMENT DATE CHECK")

ap_name = "v_ap_supplementary_clean"

if ap_name in datasets:

    df = datasets[ap_name]

    status_col = find_column(
        df,
        ["payment_status", "status"]
    )

    paid_date_col = find_column(
        df,
        ["paid_date"]
    )

    if status_col and paid_date_col:

        ap_status_profile = (
            df.groupby(status_col, dropna=False)
            .agg(
                total_records=(paid_date_col, "size"),
                missing_paid_dates=(paid_date_col, lambda x: x.isna().sum()),
                available_paid_dates=(paid_date_col, lambda x: x.notna().sum())
            )
            .reset_index()
        )

        ap_status_profile["missing_date_percentage"] = (
            ap_status_profile["missing_paid_dates"]
            / ap_status_profile["total_records"] * 100
        ).round(2)

        for _, row in ap_status_profile.iterrows():

            status = str(row[status_col]).upper()

            # Missing paid dates for OPEN/PARTIAL records
            # are not automatically treated as errors.
            if status in ["OPEN", "PARTIAL"]:

                add_business_check(
                    ap_name,
                    f"Missing paid_date for {status}",
                    row["missing_paid_dates"],
                    "Review against payment status; may be expected"
                )

            # A PAID record without a paid date needs review.
            elif status == "PAID":

                add_business_check(
                    ap_name,
                    "PAID records missing paid_date",
                    row["missing_paid_dates"],
                    "Requires investigation"
                )

    else:
        ap_status_profile = pd.DataFrame()
        print("AP status/date columns not found; check column names.")

else:
    ap_status_profile = pd.DataFrame()


# ============================================================
# 8. PAYMENT REFERENCE VALIDATION
# ============================================================

print("\nPHASE 5: PAYMENT REFERENCE CHECK")

payment_name = "v_fli_payment_clean"

if payment_name in datasets:

    df = datasets[payment_name]

    invoice_col = find_column(df, ["invoice_id"])
    bill_col = find_column(df, ["bill_id"])
    amount_col = find_column(df, ["amount"])
    fee_col = find_column(df, ["transaction_fee"])

    if invoice_col and bill_col:

        no_invoice = df[invoice_col].isna()
        no_bill = df[bill_col].isna()

        unassigned = no_invoice & no_bill
        invoice_only = df[invoice_col].notna() & no_bill
        bill_only = no_invoice & df[bill_col].notna()
        both_references = (
            df[invoice_col].notna()
            & df[bill_col].notna()
        )

        payment_reference_profile = pd.DataFrame([
            {"reference_type": "INVOICE ONLY", "payment_count": int(invoice_only.sum())},
            {"reference_type": "BILL ONLY", "payment_count": int(bill_only.sum())},
            {"reference_type": "BOTH REFERENCES", "payment_count": int(both_references.sum())},
            {"reference_type": "UNASSIGNED", "payment_count": int(unassigned.sum())}
        ])

        add_business_check(
            payment_name,
            "Payments without invoice_id and bill_id",
            unassigned.sum(),
            "Unassigned payments require investigation"
        )

    else:
        payment_reference_profile = pd.DataFrame()

    if amount_col:

        payment_amount = numeric_series(df, amount_col)

        add_business_check(
            payment_name,
            "Negative payment amounts",
            (payment_amount < 0).sum(),
            "Review payment amount sign"
        )

    if fee_col and amount_col:

        fee = numeric_series(df, fee_col)
        amount = numeric_series(df, amount_col)

        fee_exceeds_amount = (
            fee.notna()
            & amount.notna()
            & (fee > amount)
        )

        add_business_check(
            payment_name,
            "Transaction fee exceeds payment amount",
            fee_exceeds_amount.sum(),
            "Review unusually high transaction fees"
        )

else:
    payment_reference_profile = pd.DataFrame()


# ============================================================
# 9. BANK TRANSACTION SIGN PROFILE
# ============================================================

print("\nPHASE 6: BANK SIGN PROFILE")

bank_name = "v_fli_bank_statement_clean"

if bank_name in datasets:

    df = datasets[bank_name]

    amount_col = find_column(
        df,
        ["raw_transaction_amount", "transaction_amount"]
    )

    type_col = find_column(
        df,
        ["transaction_type"]
    )

    if amount_col and type_col:

        bank_sign_profile = (
            df.assign(
                sign_category=np.select(
                    [
                        numeric_series(df, amount_col) < 0,
                        numeric_series(df, amount_col) > 0,
                        numeric_series(df, amount_col) == 0
                    ],
                    ["NEGATIVE", "POSITIVE", "ZERO"],
                    default="MISSING"
                )
            )
            .groupby([type_col, "sign_category"], dropna=False)
            .size()
            .reset_index(name="transaction_count")
        )

    else:
        bank_sign_profile = pd.DataFrame()

else:
    bank_sign_profile = pd.DataFrame()


# ============================================================
# 10. ADJUSTMENT SIGN PROFILE
# ============================================================

print("\nPHASE 7: ADJUSTMENT SIGN PROFILE")

adjustment_name = "v_fli_adjustment_clean"

if adjustment_name in datasets:

    df = datasets[adjustment_name]

    amount_col = find_column(
        df,
        ["adjustment_amount"]
    )

    reason_col = find_column(
        df,
        ["adjustment_reason", "reason"]
    )

    if amount_col:

        temp = df.copy()

        temp["sign_category"] = np.select(
            [
                numeric_series(df, amount_col) < 0,
                numeric_series(df, amount_col) > 0,
                numeric_series(df, amount_col) == 0
            ],
            ["NEGATIVE", "POSITIVE", "ZERO"],
            default="MISSING"
        )

        group_columns = (
            [reason_col, "sign_category"]
            if reason_col
            else ["sign_category"]
        )

        adjustment_sign_profile = (
            temp.groupby(group_columns, dropna=False)
            .size()
            .reset_index(name="adjustment_count")
        )

    else:
        adjustment_sign_profile = pd.DataFrame()

else:
    adjustment_sign_profile = pd.DataFrame()


# ============================================================
# 11. EXPORT ALL REPORTS
# ============================================================

print("\nPHASE 8: EXPORTING REPORTS")

reports = {
    "date_validation_report.csv": pd.DataFrame(date_profiles),
    "date_sequence_checks.csv": pd.DataFrame(date_sequence_checks),
    "financial_value_flags.csv": pd.DataFrame(financial_flags),
    "financial_outliers_iqr.csv": pd.DataFrame(financial_outliers),
    "business_rule_checks.csv": pd.DataFrame(business_checks),
    "ap_paid_date_by_status.csv": ap_status_profile,
    "payment_reference_profile.csv": payment_reference_profile,
    "bank_sign_profile.csv": bank_sign_profile,
    "adjustment_sign_profile.csv": adjustment_sign_profile
}

for filename, report in reports.items():

    report.to_csv(
        OUTPUT_DIR / filename,
        index=False,
        encoding="utf-8-sig"
    )

    print(f"SAVED: {filename}")


# ============================================================
# 12. FINAL SUMMARY
# ============================================================

print("\n" + "=" * 65)
print("PHASE 3 VALIDATION COMPLETED")
print("=" * 65)

print(f"Datasets processed: {len(datasets)}")

print(
    "Date columns checked:",
    len(date_profiles)
)

print(
    "Date sequence checks:",
    len(date_sequence_checks)
)

print(
    "Financial columns checked:",
    len(financial_flags)
)

print(
    "Financial outlier checks:",
    len(financial_outliers)
)

print(
    "Business rule checks:",
    len(business_checks)
)

print(f"\nReports saved in:\n{OUTPUT_DIR}")

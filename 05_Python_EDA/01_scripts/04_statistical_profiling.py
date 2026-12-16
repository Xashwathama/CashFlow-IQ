
# ============================================================
# CASHFLOW IQ — PHASE 4.1.6
# STATISTICAL PROFILING
# ============================================================

from pathlib import Path
import json
import warnings

import numpy as np
import pandas as pd

warnings.filterwarnings("ignore")


# ------------------------------------------------------------
# 1. PROJECT PATHS
# ------------------------------------------------------------

PROJECT_ROOT = Path(__file__).resolve().parents[1]

INPUT_DIR = PROJECT_ROOT / "02_Loaded_Data"

OUTPUT_DIR = (
    PROJECT_ROOT
    / "03_outputs"
    / "phase_4_1_profiling"
    / "statistical_profiling"
)

OUTPUT_DIR.mkdir(parents=True, exist_ok=True)


# ------------------------------------------------------------
# 2. CONFIGURATION
# ------------------------------------------------------------

# Exact date-column names.
# Avoid broad substring matching because fields such as
# payment_date_check are not actual date columns.

DATE_COLUMNS = {
    "date",
    "invoice_date",
    "due_date",
    "paid_date",
    "payment_date",
    "issue_date",
    "transaction_date",
    "adjustment_date",
    "resolved_date",
    "dispute_date",
    "promise_to_pay_date",
    "onboard_date",
    "onboarding_date",
    "first_invoice_date",
    "last_invoice_date",
    "first_payment_date",
    "last_payment_date",
    "first_collection_date",
    "last_collection_date",
    "snapshot_date",
    "month_start",
    "month_end",
    "period_start",
    "period_end"
}


# Numeric identifiers should not be treated as
# continuous financial or statistical measures.

IDENTIFIER_NAMES = {
    "id",
    "invoice_number",
    "account_number",
    "phone_number",
    "postal_code",
    "zip_code",
    "reference_number"
}


# ------------------------------------------------------------
# 3. HELPER FUNCTIONS
# ------------------------------------------------------------

def is_identifier(column):

    name = column.lower().strip()

    return (
        name in IDENTIFIER_NAMES
        or name.endswith("_id")
        or name.endswith("_code")
    )


def is_date_column(column, series):

    name = column.lower().strip()

    return (
        name in DATE_COLUMNS
        or pd.api.types.is_datetime64_any_dtype(series)
    )


def safe_skew(series):

    clean = series.dropna()

    if len(clean) < 3 or clean.nunique() < 3:
        return np.nan

    return clean.skew()


def safe_percentage(numerator, denominator):

    if denominator == 0:
        return 0

    return numerator / denominator * 100


# ------------------------------------------------------------
# 4. LOAD ALL EXTRACTED DATASETS
# ------------------------------------------------------------

files = sorted(INPUT_DIR.glob("*.csv"))

if not files:

    raise FileNotFoundError(
        f"No CSV files found in {INPUT_DIR}"
    )

print("=" * 65)
print("CASHFLOW IQ — PHASE 4.1.6")
print("STATISTICAL PROFILING")
print("=" * 65)

print(f"\nInput directory: {INPUT_DIR}")
print(f"Output directory: {OUTPUT_DIR}")
print(f"Datasets discovered: {len(files)}")


# Result containers

numeric_results = []
categorical_results = []
date_results = []
outlier_results = []
dataset_results = []


# ------------------------------------------------------------
# 5. PROCESS EACH DATASET
# ------------------------------------------------------------

for file in files:

    dataset_name = file.stem

    print("\n" + "-" * 65)
    print(f"PROFILING DATASET: {dataset_name}")
    print("-" * 65)

    # --------------------------------------------------------
    # A. LOAD DATASET
    # --------------------------------------------------------

    df = pd.read_csv(file)

    rows, columns = df.shape

    print(f"Rows: {rows}")
    print(f"Columns: {columns}")

    # --------------------------------------------------------
    # B. NUMERIC COLUMN DIAGNOSTICS
    # --------------------------------------------------------

    numeric_columns = df.select_dtypes(
        include=np.number
    ).columns

    print("\nNUMERIC COLUMN DIAGNOSTICS")

    for col in numeric_columns:

        print(
            f"  {col} | "
            f"dtype={df[col].dtype} | "
            f"identifier={is_identifier(col)}"
        )

    print(
        f"Numeric columns detected: "
        f"{len(numeric_columns)}"
    )

    # --------------------------------------------------------
    # C. DATASET SUMMARY
    # --------------------------------------------------------

    total_cells = rows * columns

    missing_cells = int(
        df.isna().sum().sum()
    )

    recognized_date_columns = sum(
        is_date_column(col, df[col])
        for col in df.columns
    )

    dataset_results.append({

        "dataset": dataset_name,

        "rows": rows,

        "columns": columns,

        "total_cells": total_cells,

        "missing_cells": missing_cells,

        "missing_percentage": safe_percentage(
            missing_cells,
            total_cells
        ),

        "duplicate_rows": int(
            df.duplicated().sum()
        ),

        "numeric_columns": len(numeric_columns),

        "categorical_columns": int(
            df.select_dtypes(
                include=["object", "category"]
            ).shape[1]
        ),

        # Number of columns identified as dates
        # using the configured date schema.
        "datetime_columns": recognized_date_columns,

        "memory_usage_kb": round(
            df.memory_usage(deep=True).sum() / 1024,
            2
        )

    })

    # --------------------------------------------------------
    # D. NUMERIC STATISTICAL PROFILE
    # --------------------------------------------------------

    for column in numeric_columns:

        # Exclude numeric identifiers.
        if is_identifier(column):

            print(f"  Skipping identifier: {column}")

            continue

        s = df[column].dropna()

        if s.empty:

            print(
                f"  Skipping empty numeric column: {column}"
            )

            continue

        numeric_results.append({

            "dataset": dataset_name,

            "column": column,

            "count": len(s),

            "missing": int(
                df[column].isna().sum()
            ),

            "mean": s.mean(),

            "median": s.median(),

            "std": s.std(),

            "variance": s.var(),

            "minimum": s.min(),

            "q1": s.quantile(0.25),

            "q2": s.quantile(0.50),

            "q3": s.quantile(0.75),

            "maximum": s.max(),

            "skewness": safe_skew(s),

            "zero_count": int(
                (s == 0).sum()
            ),

            "negative_count": int(
                (s < 0).sum()
            )

        })

        # ----------------------------------------------------
        # E. IQR OUTLIER ANALYSIS
        # ----------------------------------------------------

        q1 = s.quantile(0.25)

        q3 = s.quantile(0.75)

        iqr = q3 - q1

        lower_bound = q1 - 1.5 * iqr

        upper_bound = q3 + 1.5 * iqr

        outliers = s[
            (s < lower_bound) |
            (s > upper_bound)
        ]

        outlier_results.append({

            "dataset": dataset_name,

            "column": column,

            "observations": len(s),

            "q1": q1,

            "q3": q3,

            "iqr": iqr,

            "lower_bound": lower_bound,

            "upper_bound": upper_bound,

            "outlier_count": len(outliers),

            "outlier_percentage": safe_percentage(
                len(outliers),
                len(s)
            ),

            "minimum_outlier": (
                outliers.min()
                if len(outliers)
                else np.nan
            ),

            "maximum_outlier": (
                outliers.max()
                if len(outliers)
                else np.nan
            )

        })

    # --------------------------------------------------------
    # F. CATEGORICAL PROFILE
    # --------------------------------------------------------

    for column in df.columns:

        s = df[column]

        # Skip numeric and recognized date columns.
        if (
            pd.api.types.is_numeric_dtype(s)
            or is_date_column(column, s)
        ):

            continue

        clean = s.dropna()

        if clean.empty:
            continue

        top_values = clean.value_counts().head(5)

        categorical_results.append({

            "dataset": dataset_name,

            "column": column,

            "non_null_count": len(clean),

            "missing_count": int(
                s.isna().sum()
            ),

            "unique_values": clean.nunique(),

            "top_5_values": json.dumps(

                [

                    {
                        "value": str(value),

                        "count": int(count),

                        "percentage": round(
                            count / len(clean) * 100,
                            2
                        )

                    }

                    for value, count in top_values.items()

                ]

            )

        })

    # --------------------------------------------------------
    # G. DATE PROFILE
    # --------------------------------------------------------

    for column in df.columns:

        s = df[column]

        if not is_date_column(column, s):
            continue

        raw = s.dropna()

        parsed = pd.to_datetime(
            s,
            errors="coerce",
            format="mixed"
        )

        valid = parsed.dropna()

        invalid_count = int(
            (s.notna() & parsed.isna()).sum()
        )

        date_results.append({

            "dataset": dataset_name,

            "column": column,

            "total_records": len(s),

            "missing_dates": int(
                s.isna().sum()
            ),

            "valid_dates": len(valid),

            "invalid_dates": invalid_count,

            "valid_percentage": safe_percentage(
                len(valid),
                len(raw)
            ),

            "minimum_date": (
                valid.min()
                if len(valid)
                else None
            ),

            "maximum_date": (
                valid.max()
                if len(valid)
                else None
            )

        })

    print("\nDataset profiling completed.")


# ------------------------------------------------------------
# 6. REPORT SCHEMAS
# ------------------------------------------------------------

REPORT_COLUMNS = {

    "numeric_statistical_profile.csv": [

        "dataset",
        "column",
        "count",
        "missing",
        "mean",
        "median",
        "std",
        "variance",
        "minimum",
        "q1",
        "q2",
        "q3",
        "maximum",
        "skewness",
        "zero_count",
        "negative_count"

    ],

    "categorical_statistical_profile.csv": [

        "dataset",
        "column",
        "non_null_count",
        "missing_count",
        "unique_values",
        "top_5_values"

    ],

    "date_statistical_profile.csv": [

        "dataset",
        "column",
        "total_records",
        "missing_dates",
        "valid_dates",
        "invalid_dates",
        "valid_percentage",
        "minimum_date",
        "maximum_date"

    ],

    "potential_outlier_summary.csv": [

        "dataset",
        "column",
        "observations",
        "q1",
        "q3",
        "iqr",
        "lower_bound",
        "upper_bound",
        "outlier_count",
        "outlier_percentage",
        "minimum_outlier",
        "maximum_outlier"

    ],

    "dataset_statistical_summary.csv": [

        "dataset",
        "rows",
        "columns",
        "total_cells",
        "missing_cells",
        "missing_percentage",
        "duplicate_rows",
        "numeric_columns",
        "categorical_columns",
        "datetime_columns",
        "memory_usage_kb"

    ]

}


# ------------------------------------------------------------
# 7. EXPORT FIVE STATISTICAL REPORTS
# ------------------------------------------------------------

reports = {

    "numeric_statistical_profile.csv": numeric_results,

    "categorical_statistical_profile.csv": categorical_results,

    "date_statistical_profile.csv": date_results,

    "potential_outlier_summary.csv": outlier_results,

    "dataset_statistical_summary.csv": dataset_results

}


print("\n" + "=" * 65)
print("EXPORTING STATISTICAL REPORTS")
print("=" * 65)


for filename, records in reports.items():

    output_path = OUTPUT_DIR / filename

    report_df = pd.DataFrame(
        records,
        columns=REPORT_COLUMNS[filename]
    )

    report_df.to_csv(
        output_path,
        index=False
    )

    print(

        f"{filename} | "
        f"Rows: {len(report_df)} | "
        f"Columns: {len(report_df.columns)} | "
        f"Size: {output_path.stat().st_size} bytes"

    )


# ------------------------------------------------------------
# 8. FINAL REPORT VALIDATION
# ------------------------------------------------------------

print("\n" + "=" * 65)
print("PHASE 4.1.6 — FINAL REPORT VALIDATION")
print("=" * 65)


report_frames = {}

for filename in reports:

    path = OUTPUT_DIR / filename

    if not path.exists():

        raise FileNotFoundError(
            f"Required report not found: {filename}"
        )

    if path.stat().st_size == 0:

        raise ValueError(
            f"Report is empty: {filename}"
        )

    report = pd.read_csv(path)

    expected_columns = REPORT_COLUMNS[filename]

    if report.columns.tolist() != expected_columns:

        raise ValueError(
            f"Unexpected columns in {filename}"
        )

    report_frames[filename] = report

    print(

        f"VALID: {filename} | "
        f"Rows={len(report)} | "
        f"Columns={len(report.columns)}"

    )


# ------------------------------------------------------------
# 9. FINAL EXECUTION SUMMARY
# ------------------------------------------------------------

print("\n" + "=" * 65)
print("PHASE 4.1.6 — STATISTICAL PROFILING COMPLETE")
print("=" * 65)

print(f"\nDatasets discovered: {len(files)}")

print(
    f"Datasets summarized: "
    f"{len(dataset_results)}"
)

print(
    f"Numeric profile records: "
    f"{len(numeric_results)}"
)

print(
    f"Categorical profile records: "
    f"{len(categorical_results)}"
)

print(
    f"Date profile records: "
    f"{len(date_results)}"
)

print(
    f"Potential outlier records: "
    f"{len(outlier_results)}"
)

print("\nOUTPUT LOCATION:")
print(OUTPUT_DIR)

print("\nAll five reports passed structural validation.")

print("Source datasets were not modified.")

print("\nPHASE 4.1.6 EXECUTION FINISHED.")

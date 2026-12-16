
import pandas as pd
import numpy as np
import json
from pathlib import Path

# ------------------------------------------------------------
# 1. PROJECT PATHS
# ------------------------------------------------------------

PROJECT_DIR = Path(__file__).resolve().parent

DATA_DIR = PROJECT_DIR / "02_Loaded_Data"
OUTPUT_DIR = PROJECT_DIR / "04_outputs" / "profiling"

OUTPUT_DIR.mkdir(parents=True, exist_ok=True)

# ------------------------------------------------------------
# 2. LOAD ALL DATASETS
# ------------------------------------------------------------

csv_files = sorted(DATA_DIR.glob("*.csv"))

if not csv_files:
    raise FileNotFoundError(
        f"No CSV files found in: {DATA_DIR}\n"
        "Run the previous database loading script first."
    )

datasets = {}

for file in csv_files:
    dataset_name = file.stem
    df = pd.read_csv(file)
    datasets[dataset_name] = df

print("=" * 65)
print("CASHFLOW IQ — DATA PROFILING")
print("=" * 65)

print(f"\nDatasets loaded: {len(datasets)}")

# ------------------------------------------------------------
# 3. INITIALIZE PROFILE COLLECTIONS
# ------------------------------------------------------------

dataset_profiles = []
column_profiles = []
missing_profiles = []
numeric_profiles = []
categorical_profiles = []

# ------------------------------------------------------------
# 4. PROFILE EACH DATASET
# ------------------------------------------------------------

for name, df in datasets.items():

    print(f"\nProfiling: {name}")

    rows, columns = df.shape

    missing_cells = int(df.isna().sum().sum())
    total_cells = rows * columns

    duplicate_rows = int(df.duplicated().sum())

    memory_mb = round(
        df.memory_usage(deep=True).sum() / (1024 ** 2), 3
    )

    # Dataset-level profile
    dataset_profiles.append({
        "dataset": name,
        "rows": rows,
        "columns": columns,
        "total_cells": total_cells,
        "missing_cells": missing_cells,
        "missing_percentage": round(
            (missing_cells / total_cells * 100)
            if total_cells else 0, 2
        ),
        "duplicate_rows": duplicate_rows,
        "memory_mb": memory_mb
    })

    # --------------------------------------------------------
    # 5. COLUMN-LEVEL PROFILE
    # --------------------------------------------------------

    for col in df.columns:

        series = df[col]

        missing_count = int(series.isna().sum())
        non_null_count = int(series.notna().sum())
        unique_count = int(series.nunique(dropna=True))

        unique_percentage = round(
            (unique_count / non_null_count * 100)
            if non_null_count else 0, 2
        )

        sample_values = (
            series.dropna()
            .astype(str)
            .drop_duplicates()
            .head(5)
            .tolist()
        )

        column_profiles.append({
            "dataset": name,
            "column": col,
            "data_type": str(series.dtype),
            "non_null_count": non_null_count,
            "missing_count": missing_count,
            "missing_percentage": round(
                missing_count / rows * 100 if rows else 0, 2
            ),
            "unique_count": unique_count,
            "unique_percentage": unique_percentage,
            "sample_values": json.dumps(sample_values)
        })

        # Missing-value report
        if missing_count > 0:
            missing_profiles.append({
                "dataset": name,
                "column": col,
                "missing_count": missing_count,
                "missing_percentage": round(
                    missing_count / rows * 100 if rows else 0, 2
                )
            })

        # ----------------------------------------------------
        # 6. NUMERIC PROFILE
        # ----------------------------------------------------

        if pd.api.types.is_numeric_dtype(series):

            numeric_profiles.append({
                "dataset": name,
                "column": col,
                "minimum": series.min(),
                "maximum": series.max(),
                "mean": series.mean(),
                "median": series.median(),
                "standard_deviation": series.std(),
                "zero_count": int((series == 0).sum()),
                "negative_count": int((series < 0).sum()),
                "unique_count": unique_count
            })

        # ----------------------------------------------------
        # 7. CATEGORICAL PROFILE
        # ----------------------------------------------------

        elif (
            pd.api.types.is_object_dtype(series)
            or isinstance(series.dtype, pd.CategoricalDtype)
            or pd.api.types.is_bool_dtype(series)
        ):

            top_values = (
                series.value_counts(dropna=False)
                .head(5)
                .to_dict()
            )

            categorical_profiles.append({
                "dataset": name,
                "column": col,
                "unique_count": unique_count,
                "most_frequent_values": json.dumps(
                    {str(k): int(v) for k, v in top_values.items()}
                )
            })

# ------------------------------------------------------------
# 8. CONVERT RESULTS TO DATAFRAMES
# ------------------------------------------------------------

dataset_report = pd.DataFrame(dataset_profiles)
column_report = pd.DataFrame(column_profiles)
missing_report = pd.DataFrame(missing_profiles)
numeric_report = pd.DataFrame(numeric_profiles)
categorical_report = pd.DataFrame(categorical_profiles)

# ------------------------------------------------------------
# 9. SAVE REPORTS
# ------------------------------------------------------------

reports = {
    "dataset_overview.csv": dataset_report,
    "column_profile.csv": column_report,
    "missing_values.csv": missing_report,
    "numeric_profile.csv": numeric_report,
    "categorical_profile.csv": categorical_report
}

for filename, report in reports.items():

    report.to_csv(
        OUTPUT_DIR / filename,
        index=False,
        encoding="utf-8-sig"
    )

    print(f"SAVED: {filename}")

# ------------------------------------------------------------
# 10. DISPLAY FINAL SUMMARY
# ------------------------------------------------------------

print("\n" + "=" * 65)
print("DATA PROFILING COMPLETED")
print("=" * 65)

print(f"\nTotal datasets: {len(datasets)}")
print(f"Total rows: {dataset_report['rows'].sum():,}")
print(f"Total columns: {dataset_report['columns'].sum():,}")
print(f"Total duplicate rows: {dataset_report['duplicate_rows'].sum():,}")

print("\nDataset Overview:")
print(
    dataset_report[
        ["dataset", "rows", "columns",
         "missing_cells", "duplicate_rows"]
    ].to_string(index=False)
)

print(f"\nReports saved at:\n{OUTPUT_DIR}")

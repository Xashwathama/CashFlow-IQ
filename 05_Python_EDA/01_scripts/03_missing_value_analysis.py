
# ============================================================
# CASHFLOW IQ
# PHASE 4.1 — ADVANCED PYTHON EDA
# TASK 4.1.5 — MISSING VALUE ANALYSIS
# ============================================================

import pandas as pd
import numpy as np
import matplotlib.pyplot as plt
import seaborn as sns

from pathlib import Path

# ------------------------------------------------------------
# 1. PROJECT DIRECTORY CONFIGURATION
# ------------------------------------------------------------

PROJECT_DIR = Path(__file__).resolve().parents[1]

DATA_DIR = PROJECT_DIR / "02_Loaded_Data"

OUTPUT_DIR = (
    PROJECT_DIR
    / "03_outputs"
    / "phase_4_1_profiling"
    / "missing_value_analysis"
)

OUTPUT_DIR.mkdir(parents=True, exist_ok=True)

print("\n" + "=" * 75)
print("CASHFLOW IQ - PHASE 4.1")
print("TASK 4.1.5 - MISSING VALUE ANALYSIS")
print("=" * 75)


# ------------------------------------------------------------
# 2. VALIDATED SOURCE VIEW LIST
# ------------------------------------------------------------

VIEW_NAMES = [

    # AR / AP

    "v_ar_invoice_clean",
    "v_ar_snapshot_20260630",
    "v_ar_customer_summary",
    "v_ar_aging_summary",
    "v_ar_monthly_summary",
    "v_ar_monthly_collections",
    "v_ap_supplementary_clean",
    "v_ap_vendor_summary",

    # FINANCIAL LEDGER

    "v_fli_sales_invoice_clean",
    "v_fli_vendor_bill_clean",
    "v_fli_payment_clean",
    "v_fli_bank_statement_clean",
    "v_fli_adjustment_clean",
    "v_fli_account_summary",
    "v_fli_monthly_sales_summary",
    "v_fli_monthly_bill_summary",
    "v_fli_monthly_payment_summary",
    "v_fli_monthly_bank_summary",
    "v_fli_monthly_adjustment_summary"
]


# ------------------------------------------------------------
# 3. LOAD ALL 19 DATASETS
# ------------------------------------------------------------

print("\n[STEP 1] LOADING DATASETS")

datasets = {}

for view_name in VIEW_NAMES:

    file_path = DATA_DIR / f"{view_name}.csv"

    if not file_path.exists():
        raise FileNotFoundError(
            f"Missing dataset: {file_path}"
        )

    df = pd.read_csv(
        file_path,
        low_memory=False,
        keep_default_na=False
    )

    datasets[view_name] = df

    print(
        f"LOADED: {view_name:<40}"
        f"Rows: {len(df):>8,} | "
        f"Columns: {len(df.columns):>3}"
    )

if len(datasets) != 19:
    raise RuntimeError(
        "Expected 19 datasets. Loading incomplete."
    )

print("\nAll 19 datasets loaded successfully.")


# ------------------------------------------------------------
# 4. DETECT NULL AND BLANK VALUES
# ------------------------------------------------------------

print("\n[STEP 2] DETECTING MISSING VALUES")

missing_masks = {}

for name, df in datasets.items():

    masks = pd.DataFrame(
        False,
        index=df.index,
        columns=df.columns
    )

    for col in df.columns:

        null_mask = df[col].isna()

        blank_mask = df[col].map(
            lambda value:
            isinstance(value, str)
            and value.strip() == ""
        )

        masks[col] = null_mask | blank_mask

    missing_masks[name] = masks

print("NULL and blank-value detection completed.")


# ------------------------------------------------------------
# 5. COLUMN-LEVEL MISSING VALUE ANALYSIS
# ------------------------------------------------------------

print("\n[STEP 3] COLUMN-LEVEL ANALYSIS")

column_results = []

for name, df in datasets.items():

    masks = missing_masks[name]

    for col in df.columns:

        missing_count = int(
            masks[col].sum()
        )

        total_records = len(df)

        missing_percentage = (
            missing_count / total_records * 100
            if total_records > 0 else 0
        )

        if missing_percentage == 0:
            priority = "NO MISSING"
        elif missing_percentage <= 5:
            priority = "LOW"
        elif missing_percentage <= 20:
            priority = "MODERATE"
        else:
            priority = "HIGH"

        column_results.append({

            "view_name": name,

            "column_name": col,

            "data_type": str(df[col].dtype),

            "total_records": total_records,

            "missing_count": missing_count,

            "non_missing_count": (
                total_records - missing_count
            ),

            "missing_percentage": round(
                missing_percentage, 2
            ),

            "unique_non_missing": int(
                df.loc[~masks[col], col].nunique()
            ),

            "investigation_priority": priority

        })

column_missingness = pd.DataFrame(column_results)

column_missingness = column_missingness.sort_values(
    ["missing_percentage", "missing_count"],
    ascending=False
)

print("\nTOP 30 COLUMNS WITH MISSING VALUES")

print(
    column_missingness[
        column_missingness["missing_count"] > 0
    ].head(30).to_string(index=False)
)


# ------------------------------------------------------------
# 6. DATASET-LEVEL MISSING VALUE ANALYSIS
# ------------------------------------------------------------

print("\n[STEP 4] DATASET-LEVEL ANALYSIS")

dataset_results = []

for name, df in datasets.items():

    masks = missing_masks[name]

    total_cells = df.shape[0] * df.shape[1]

    total_missing = int(
        masks.to_numpy().sum()
    )

    total_rows_with_missing = int(
        masks.any(axis=1).sum()
    )

    total_columns_with_missing = int(
        masks.any(axis=0).sum()
    )

    dataset_results.append({

        "view_name": name,

        "total_rows": df.shape[0],

        "total_columns": df.shape[1],

        "total_cells": total_cells,

        "total_missing_values": total_missing,

        "missing_cell_percentage": round(
            total_missing / total_cells * 100,
            2
        ) if total_cells else 0,

        "rows_with_missing_values": (
            total_rows_with_missing
        ),

        "rows_without_missing_values": (
            df.shape[0] - total_rows_with_missing
        ),

        "columns_with_missing_values": (
            total_columns_with_missing
        )

    })

dataset_missingness = pd.DataFrame(dataset_results)

dataset_missingness = dataset_missingness.sort_values(
    "missing_cell_percentage",
    ascending=False
)

print(dataset_missingness.to_string(index=False))


# ------------------------------------------------------------
# 7. ROW-LEVEL MISSING VALUE ANALYSIS
# ------------------------------------------------------------

print("\n[STEP 5] ROW-LEVEL ANALYSIS")

row_results = []

for name, df in datasets.items():

    masks = missing_masks[name]

    missing_per_row = masks.sum(axis=1)

    for index, count in missing_per_row.items():

        row_results.append({

            "view_name": name,

            "row_index": index,

            "total_columns": df.shape[1],

            "missing_columns_count": int(count),

            "non_missing_columns_count": (
                df.shape[1] - int(count)
            ),

            "missing_percentage": round(
                int(count) / df.shape[1] * 100,
                2
            ) if df.shape[1] else 0

        })

row_missingness = pd.DataFrame(row_results)

print("\nTOP 20 ROWS WITH THE HIGHEST MISSINGNESS")

print(
    row_missingness.sort_values(
        "missing_percentage",
        ascending=False
    ).head(20).to_string(index=False)
)


# ------------------------------------------------------------
# 8. MISSINGNESS PATTERN ANALYSIS
# ------------------------------------------------------------

print("\n[STEP 6] MISSINGNESS PATTERN ANALYSIS")

pattern_results = []

for name, df in datasets.items():

    masks = missing_masks[name]

    missing_columns = list(
        masks.columns[masks.any(axis=0)]
    )

    if not missing_columns:

        pattern_results.append({

            "view_name": name,

            "missing_pattern": "NO MISSING VALUES",

            "record_count": len(df),

            "pattern_percentage": 100.0

        })

        continue

    pattern_labels = masks.apply(
        lambda row: " | ".join(
            col for col in missing_columns
            if row[col]
        ) or "NO MISSING VALUES",
        axis=1
    )

    pattern_counts = pattern_labels.value_counts()

    for pattern, count in pattern_counts.items():

        pattern_results.append({

            "view_name": name,

            "missing_pattern": pattern,

            "record_count": int(count),

            "pattern_percentage": round(
                count / len(df) * 100, 2
            ) if len(df) else 0

        })

missingness_patterns = pd.DataFrame(pattern_results)

print("\nMOST COMMON MISSINGNESS PATTERNS")

print(
    missingness_patterns.sort_values(
        "record_count",
        ascending=False
    ).head(30).to_string(index=False)
)


# ------------------------------------------------------------
# 9. VISUALIZATION 1 — TOP 30 MISSING COLUMNS
# ------------------------------------------------------------

print("\n[STEP 7] CREATING VISUALIZATIONS")

top_missing = (
    column_missingness[
        column_missingness["missing_count"] > 0
    ]
    .head(30)
    .copy()
)

if not top_missing.empty:

    top_missing["column_label"] = (
        top_missing["view_name"]
        + " | "
        + top_missing["column_name"]
    )

    top_missing = top_missing.sort_values(
        "missing_percentage",
        ascending=True
    )

    plt.figure(figsize=(13, max(7, len(top_missing) * 0.35)))

    plt.barh(
        top_missing["column_label"],
        top_missing["missing_percentage"]
    )

    plt.xlabel("Missing Values (%)")
    plt.ylabel("Dataset | Column")

    plt.title(
        "Top 30 Columns by Missing Value Percentage"
    )

    plt.tight_layout()

    plt.savefig(
        OUTPUT_DIR / "top_30_missing_columns.png",
        dpi=300,
        bbox_inches="tight"
    )

    plt.show()

else:
    print("No missing values detected for this chart.")


# ------------------------------------------------------------
# 10. VISUALIZATION 2 — MISSINGNESS HEATMAP
# ------------------------------------------------------------

heatmap_data = (
    column_missingness
    .pivot(
        index="view_name",
        columns="column_name",
        values="missing_percentage"
    )
)

if not heatmap_data.empty:

    plt.figure(
        figsize=(
            max(14, heatmap_data.shape[1] * 0.35),
            max(7, heatmap_data.shape[0] * 0.5)
        )
    )

    sns.heatmap(
        heatmap_data,
        cmap="YlOrRd",
        vmin=0,
        vmax=100,
        linewidths=0.2,
        annot=False,
        cbar_kws={
            "label": "Missing Values (%)"
        }
    )

    plt.title(
        "Missing Value Distribution Across 19 Views"
    )

    plt.xlabel("Column Names")
    plt.ylabel("Reporting Views")

    plt.xticks(rotation=90)
    plt.tight_layout()

    plt.savefig(
        OUTPUT_DIR / "missingness_heatmap.png",
        dpi=300,
        bbox_inches="tight"
    )

    plt.show()


# ------------------------------------------------------------
# 11. EXPORT ALL REPORTS
# ------------------------------------------------------------

print("\n[STEP 8] EXPORTING REPORTS")

column_missingness.to_csv(
    OUTPUT_DIR / "column_missingness.csv",
    index=False
)

dataset_missingness.to_csv(
    OUTPUT_DIR / "dataset_missingness.csv",
    index=False
)

row_missingness.to_csv(
    OUTPUT_DIR / "row_missingness.csv",
    index=False
)

missingness_patterns.to_csv(
    OUTPUT_DIR / "missingness_patterns.csv",
    index=False
)


# ------------------------------------------------------------
# 12. AUTOMATED VALIDATION
# ------------------------------------------------------------

print("\n[STEP 9] VALIDATION")

assert len(datasets) == 19

assert len(dataset_missingness) == 19

assert column_missingness["missing_count"].sum() == sum(
    int(mask.to_numpy().sum())
    for mask in missing_masks.values()
)

assert (
    dataset_missingness["total_missing_values"].sum()
    == column_missingness["missing_count"].sum()
)

print("Dataset count validation: PASSED")
print("Column missingness validation: PASSED")
print("Dataset missingness validation: PASSED")
print("Missingness reconciliation: PASSED")


# ------------------------------------------------------------
# 13. FINAL SUMMARY
# ------------------------------------------------------------

total_records = sum(
    len(df) for df in datasets.values()
)

total_missing = int(
    dataset_missingness["total_missing_values"].sum()
)

total_cells = int(
    dataset_missingness["total_cells"].sum()
)

print("\n" + "=" * 75)
print("PHASE 4.1 - TASK 4.1.5 COMPLETED")
print("=" * 75)

print("Datasets analyzed:", len(datasets))

print("Total records:", f"{total_records:,}")

print("Total cells:", f"{total_cells:,}")

print("Total missing values:", f"{total_missing:,}")

print(
    "Overall missing percentage:",
    round(total_missing / total_cells * 100, 2)
    if total_cells else 0,
    "%"
)

print(
    "Columns with missing values:",
    int((column_missingness["missing_count"] > 0).sum())
)

print(
    "Rows containing missing values:",
    int(dataset_missingness["rows_with_missing_values"].sum())
)

print("\nOUTPUT DIRECTORY:")
print(OUTPUT_DIR)

print("\nGENERATED FILES:")

for file in sorted(OUTPUT_DIR.iterdir()):
    print("-", file.name)

print("\nMISSING VALUE ANALYSIS SUCCESSFULLY COMPLETED.")

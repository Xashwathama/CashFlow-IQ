
import os
import getpass
import warnings
from itertools import combinations

import numpy as np
import pandas as pd
import matplotlib.pyplot as plt
import seaborn as sns

from sqlalchemy import create_engine
from sqlalchemy.engine import URL

warnings.filterwarnings("ignore")

# --------------------------------------------------
# 1. CONFIGURATION
# --------------------------------------------------

BASE_DIR = os.path.dirname(os.path.abspath(__file__))
OUTPUT_DIR = os.path.join(
    BASE_DIR, "04_outputs", "phase4", "correlation_drivers"
)
CHART_DIR = os.path.join(OUTPUT_DIR, "charts")

os.makedirs(CHART_DIR, exist_ok=True)

DB_HOST = "localhost"
DB_PORT = 3306
DB_NAME = "cashflow_iq"
DB_USER = "root"

# Reporting views only — do not modify source tables/views.
VIEWS = {
    "ar_monthly_summary": {
        "view": "v_ar_monthly_summary",
        "date": "invoice_month"
    },
    "ar_monthly_collections": {
        "view": "v_ar_monthly_collections",
        "date": "collection_month"
    },
    "ap_supplementary": {
        "view": "v_ap_supplementary_clean",
        "date": "invoice_date"
    },
    "fli_monthly_sales": {
        "view": "v_fli_monthly_sales_summary",
        "date": "invoice_month"
    },
    "fli_monthly_bills": {
        "view": "v_fli_monthly_bill_summary",
        "date": "bill_due_month"
    },
    "fli_monthly_payments": {
        "view": "v_fli_monthly_payment_summary",
        "date": "payment_month"
    },
    "fli_monthly_adjustments": {
        "view": "v_fli_monthly_adjustment_summary",
        "date": "adjustment_month"
    },
    "fli_monthly_bank": {
        "view": "v_fli_monthly_bank_summary",
        "date": "transaction_month"
    }
}

# --------------------------------------------------
# 2. DATABASE CONNECTION
# --------------------------------------------------

password = getpass.getpass("MySQL password: ")

connection_url = URL.create(
    drivername="mysql+pymysql",
    username=DB_USER,
    password=password,
    host=DB_HOST,
    port=DB_PORT,
    database=DB_NAME
)

engine = create_engine(connection_url)

# --------------------------------------------------
# 3. LOAD REPORTING VIEWS
# --------------------------------------------------

data = {}
schema_rows = []

for key, config in VIEWS.items():
    view_name = config["view"]

    try:
        df = pd.read_sql(
            f"SELECT * FROM `{view_name}`",
            engine
        )

        data[key] = df

        for column in df.columns:
            schema_rows.append({
                "dataset": key,
                "view": view_name,
                "column": column,
                "dtype": str(df[column].dtype),
                "non_null_count": int(df[column].notna().sum()),
                "unique_values": int(df[column].nunique(dropna=True))
            })

        print(f"Loaded {view_name}: {df.shape}")

    except Exception as error:
        print(f"Could not load {view_name}: {error}")

pd.DataFrame(schema_rows).to_csv(
    os.path.join(OUTPUT_DIR, "view_schema_inventory.csv"),
    index=False
)

if not data:
    raise RuntimeError("No reporting views could be loaded.")

# --------------------------------------------------
# 4. IDENTIFY NUMERIC COLUMNS
# --------------------------------------------------

numeric_data = {}

for name, df in data.items():
    numeric_cols = df.select_dtypes(
        include=[np.number]
    ).columns.tolist()

    if len(numeric_cols) >= 2:
        numeric_data[name] = df[numeric_cols].copy()

# --------------------------------------------------
# 5. WITHIN-VIEW CORRELATIONS
# --------------------------------------------------

correlation_records = []

for name, df in numeric_data.items():

    # Exclude constant columns and columns with too few values.
    usable = df.loc[
        :, (df.nunique(dropna=True) > 1)
    ]

    if usable.shape[1] < 2:
        continue

    pearson = usable.corr(method="pearson")
    spearman = usable.corr(method="spearman")

    pearson.to_csv(
        os.path.join(OUTPUT_DIR, f"{name}_pearson_matrix.csv")
    )

    spearman.to_csv(
        os.path.join(OUTPUT_DIR, f"{name}_spearman_matrix.csv")
    )

    for col1, col2 in combinations(usable.columns, 2):
        pair = usable[[col1, col2]].dropna()

        if len(pair) < 3:
            continue

        correlation_records.append({
            "dataset": name,
            "metric_1": col1,
            "metric_2": col2,
            "observations": len(pair),
            "pearson_r": pair[col1].corr(
                pair[col2], method="pearson"
            ),
            "spearman_r": pair[col1].corr(
                pair[col2], method="spearman"
            )
        })

    # Heatmap
    plt.figure(figsize=(11, 8))
    sns.heatmap(
        pearson,
        annot=True,
        fmt=".2f",
        cmap="coolwarm",
        center=0,
        linewidths=0.5
    )
    plt.title(f"{name.replace('_', ' ').title()} - Pearson Correlation")
    plt.tight_layout()
    plt.savefig(
        os.path.join(CHART_DIR, f"{name}_correlation_heatmap.png"),
        dpi=150
    )
    plt.close()

correlation_df = pd.DataFrame(correlation_records)

correlation_df.to_csv(
    os.path.join(OUTPUT_DIR, "within_view_correlations.csv"),
    index=False
)


# --------------------------------------------------
# 6. MONTHLY CROSS-VIEW COMPARISONS — FIXED
# --------------------------------------------------

monthly_frames = {}

for key, config in VIEWS.items():

    if key not in data:
        continue

    df = data[key].copy()
    date_col = config["date"]

    if date_col not in df.columns:
        print(f"Date column missing: {key}.{date_col}")
        continue

    df[date_col] = pd.to_datetime(
        df[date_col], errors="coerce"
    )

    df = df.dropna(subset=[date_col]).copy()

    numeric_cols = df.select_dtypes(
        include=[np.number]
    ).columns.tolist()

    if not numeric_cols:
        continue

    df["month"] = (
        df[date_col].dt.to_period("M").dt.to_timestamp()
    )

    monthly = (
        df.groupby("month")[numeric_cols]
        .sum(min_count=1)
        .reset_index()
    )

    monthly_frames[key] = monthly

    monthly.to_csv(
        os.path.join(
            OUTPUT_DIR,
            f"{key}_monthly_rebuilt.csv"
        ),
        index=False
    )


# Compare only relevant dataset pairs.
comparison_groups = [
    ("ar_monthly_summary", "ar_monthly_collections"),
    ("fli_monthly_sales", "fli_monthly_bills"),
    ("fli_monthly_sales", "fli_monthly_payments"),
    ("fli_monthly_bills", "fli_monthly_payments"),
    ("fli_monthly_payments", "fli_monthly_bank")
]

cross_records = []

for left_name, right_name in comparison_groups:

    if left_name not in monthly_frames:
        continue

    if right_name not in monthly_frames:
        continue

    left = monthly_frames[left_name].copy()
    right = monthly_frames[right_name].copy()

    # Prefix numeric metric names before merging.
    # This prevents duplicate-column suffix errors.
    left_cols = [
        col for col in left.columns
        if col != "month"
    ]

    right_cols = [
        col for col in right.columns
        if col != "month"
    ]

    left = left.rename(columns={
        col: f"{left_name}__{col}"
        for col in left_cols
    })

    right = right.rename(columns={
        col: f"{right_name}__{col}"
        for col in right_cols
    })

    merged = left.merge(
        right,
        on="month",
        how="inner"
    )

    left_metrics = [
        f"{left_name}__{col}"
        for col in left_cols
    ]

    right_metrics = [
        f"{right_name}__{col}"
        for col in right_cols
    ]

    for col1 in left_metrics:
        for col2 in right_metrics:

            pair = merged[[col1, col2]].dropna()

            if len(pair) < 3:
                continue

            if pair[col1].nunique() < 2:
                continue

            if pair[col2].nunique() < 2:
                continue

            pearson_r = pair[col1].corr(
                pair[col2],
                method="pearson"
            )

            spearman_r = pair[col1].corr(
                pair[col2],
                method="spearman"
            )

            cross_records.append({
                "left_dataset": left_name,
                "left_metric": col1.split("__", 1)[1],
                "right_dataset": right_name,
                "right_metric": col2.split("__", 1)[1],
                "overlapping_months": len(pair),
                "pearson_r": pearson_r,
                "spearman_r": spearman_r
            })


cross_df = pd.DataFrame(cross_records)

cross_df.to_csv(
    os.path.join(
        OUTPUT_DIR,
        "cross_view_monthly_correlations.csv"
    ),
    index=False
)

print(
    "\nCross-view correlation pairs generated:",
    len(cross_df)
)


# --------------------------------------------------
# 7. AR MONTHLY DRIVER ANALYSIS
# --------------------------------------------------

if "ar_monthly_summary" in monthly_frames:

    ar = monthly_frames["ar_monthly_summary"].copy()

    if {"invoice_count", "invoiced_amount"}.issubset(ar.columns):
        ar["average_invoice_value_recalculated"] = (
            ar["invoiced_amount"] / ar["invoice_count"].replace(0, np.nan)
        )

    ar.to_csv(
        os.path.join(OUTPUT_DIR, "ar_invoicing_driver_analysis.csv"),
        index=False
    )

if "ar_monthly_collections" in monthly_frames:

    collections = monthly_frames[
        "ar_monthly_collections"
    ].copy()

    if {"total_collected", "application_count"}.issubset(
        collections.columns
    ):
        collections["average_collection_per_application"] = (
            collections["total_collected"]
            / collections["application_count"].replace(0, np.nan)
        )

    collections.to_csv(
        os.path.join(OUTPUT_DIR, "ar_collection_driver_analysis.csv"),
        index=False
    )

# --------------------------------------------------
# 8. MONTHLY CHANGE / VOLATILITY
# --------------------------------------------------

volatility_records = []

for name, monthly in monthly_frames.items():

    for col in monthly.select_dtypes(
        include=[np.number]
    ).columns:

        series = monthly[col].replace(
            [np.inf, -np.inf], np.nan
        ).dropna()

        if len(series) < 3:
            continue

        changes = series.diff().dropna()

        volatility_records.append({
            "dataset": name,
            "metric": col,
            "observations": len(series),
            "mean": series.mean(),
            "median": series.median(),
            "std_dev": series.std(),
            "minimum": series.min(),
            "maximum": series.max(),
            "absolute_monthly_change_mean": changes.abs().mean(),
            "absolute_monthly_change_max": changes.abs().max()
        })

pd.DataFrame(volatility_records).to_csv(
    os.path.join(OUTPUT_DIR, "monthly_metric_volatility.csv"),
    index=False
)

# --------------------------------------------------
# 9. COMPLETION
# --------------------------------------------------

print("\nPHASE 4.3 COMPLETE")
print(f"Outputs saved to: {OUTPUT_DIR}")

engine.dispose()


# ============================================================
# CASHFLOW IQ — PHASE 4: DEEPER EXPLORATORY DATA ANALYSIS
# 4.1 Distributions | 4.2 Date Inventory | 4.3 Correlations
# ============================================================

import pandas as pd
import numpy as np
import matplotlib.pyplot as plt
import seaborn as sns

from pathlib import Path
from getpass import getpass
from sqlalchemy import create_engine, URL

# ------------------------------------------------------------
# 1. DATABASE CONNECTION
# ------------------------------------------------------------

DB_HOST = "localhost"
DB_PORT = 3306
DB_NAME = "cashflow_iq"
DB_USER = input("MySQL username: ")
DB_PASSWORD = getpass("MySQL password: ")

connection_url = URL.create(
    drivername="mysql+pymysql",
    username=DB_USER,
    password=DB_PASSWORD,
    host=DB_HOST,
    port=DB_PORT,
    database=DB_NAME
)

engine = create_engine(connection_url)

with engine.connect() as conn:
    print("MySQL connection successful!")

# ------------------------------------------------------------
# 2. OUTPUT DIRECTORIES
# ------------------------------------------------------------

BASE_DIR = Path(__file__).resolve().parent

OUTPUT_DIR = BASE_DIR / "04_outputs" / "phase4"
DIST_DIR = OUTPUT_DIR / "distributions"
CORR_DIR = OUTPUT_DIR / "correlations"

for folder in [OUTPUT_DIR, DIST_DIR, CORR_DIR]:
    folder.mkdir(parents=True, exist_ok=True)

sns.set_theme(style="whitegrid", context="notebook")

# ------------------------------------------------------------
# 3. VALIDATED REPORTING VIEWS
# ------------------------------------------------------------

views = [
    "v_ap_supplementary_clean",
    "v_ap_vendor_summary",
    "v_ar_aging_summary",
    "v_ar_customer_summary",
    "v_ar_invoice_clean",
    "v_ar_monthly_collections",
    "v_ar_monthly_summary",
    "v_ar_snapshot_20260630",
    "v_fli_account_summary",
    "v_fli_adjustment_clean",
    "v_fli_bank_statement_clean",
    "v_fli_monthly_adjustment_summary",
    "v_fli_monthly_bank_summary",
    "v_fli_monthly_bill_summary",
    "v_fli_monthly_payment_summary",
    "v_fli_monthly_sales_summary",
    "v_fli_payment_clean",
    "v_fli_sales_invoice_clean",
    "v_fli_vendor_bill_clean"
]

# ------------------------------------------------------------
# 4. LOAD DATA
# ------------------------------------------------------------

data = {}

for view in views:
    try:
        df = pd.read_sql(
            f"SELECT * FROM `{view}`",
            engine
        )

        data[view] = df

        print(
            f"{view}: "
            f"{df.shape[0]} rows x {df.shape[1]} columns"
        )

    except Exception as e:
        print(f"ERROR loading {view}: {e}")

print("\nTotal views loaded:", len(data))

# ------------------------------------------------------------
# 5. NUMERICAL COLUMN IDENTIFICATION
# ------------------------------------------------------------

def get_numeric_columns(df):

    numeric_cols = df.select_dtypes(
        include=np.number
    ).columns.tolist()

    # Remove identifiers from financial analysis
    numeric_cols = [
        col for col in numeric_cols
        if not col.lower().endswith("_id")
        and col.lower() not in ["id"]
    ]

    return numeric_cols

# ------------------------------------------------------------
# 6. DISTRIBUTION PROFILING
# ------------------------------------------------------------

distribution_reports = []

for view, df in data.items():

    numeric_cols = get_numeric_columns(df)

    if not numeric_cols:
        continue

    for col in numeric_cols:

        series = df[col].dropna()

        if series.empty:
            continue

        q1 = series.quantile(0.25)
        q3 = series.quantile(0.75)
        iqr = q3 - q1

        lower = q1 - 1.5 * iqr
        upper = q3 + 1.5 * iqr

        distribution_reports.append({
            "dataset": view,
            "column": col,
            "count": series.count(),
            "mean": series.mean(),
            "median": series.median(),
            "std": series.std(),
            "minimum": series.min(),
            "q1": q1,
            "q3": q3,
            "maximum": series.max(),
            "skewness": series.skew(),
            "kurtosis": series.kurtosis(),
            "iqr_outliers": (
                (series < lower) | (series > upper)
            ).sum()
        })

        # Limit charts per view to avoid excessive output
        # Full numerical report is still retained.
        
    chart_cols = [
        c for c in numeric_cols
        if not df[c].dropna().empty
    ][:6]

    for col in chart_cols:

        fig, axes = plt.subplots(
            1, 2, figsize=(12, 4)
        )

        sns.histplot(
            df[col].dropna(),
            kde=True,
            ax=axes[0]
        )

        axes[0].set_title(
            f"Distribution of {col}"
        )

        sns.boxplot(
            x=df[col].dropna(),
            ax=axes[1]
        )

        axes[1].set_title(
            f"Boxplot of {col}"
        )

        fig.suptitle(view, fontsize=12)
        plt.tight_layout()

        filename = (
            f"{view}_{col}_distribution.png"
            .replace("/", "_")
        )

        plt.savefig(
            DIST_DIR / filename,
            dpi=150,
            bbox_inches="tight"
        )

        plt.close()

# Export distribution report
distribution_df = pd.DataFrame(
    distribution_reports
)

distribution_df.to_csv(
    OUTPUT_DIR / "numeric_distribution_report.csv",
    index=False
)

print("\nDistribution analysis completed!")

# ------------------------------------------------------------
# 7. DATE COLUMN INVENTORY
# ------------------------------------------------------------

date_reports = []

for view, df in data.items():

    date_cols = [
        col for col in df.columns
        if "date" in col.lower()
        or "month" in col.lower()
    ]

    for col in date_cols:

        parsed = pd.to_datetime(
            df[col],
            errors="coerce",
            dayfirst=True
        )

        valid = parsed.dropna()

        date_reports.append({
            "dataset": view,
            "column": col,
            "total_rows": len(df),
            "valid_dates": len(valid),
            "missing_or_unparsed": parsed.isna().sum(),
            "minimum_date": (
                valid.min() if not valid.empty else None
            ),
            "maximum_date": (
                valid.max() if not valid.empty else None
            )
        })

pd.DataFrame(date_reports).to_csv(
    OUTPUT_DIR / "phase4_date_inventory.csv",
    index=False
)

print("Date inventory completed!")

# ------------------------------------------------------------
# 8. CORRELATION ANALYSIS
# ------------------------------------------------------------

correlation_reports = []

for view, df in data.items():

    numeric_cols = get_numeric_columns(df)

    # Correlation needs at least two numerical columns
    if len(numeric_cols) < 2:
        continue

    corr = df[numeric_cols].corr(
        method="pearson",
        min_periods=3
    )

    corr.to_csv(
        CORR_DIR / f"{view}_correlation.csv"
    )

    # Heatmap
    if len(numeric_cols) <= 15:

        plt.figure(figsize=(10, 7))

        sns.heatmap(
            corr,
            annot=True,
            fmt=".2f",
            cmap="coolwarm",
            center=0,
            square=True
        )

        plt.title(
            f"Correlation Heatmap — {view}"
        )

        plt.tight_layout()

        plt.savefig(
            CORR_DIR / f"{view}_heatmap.png",
            dpi=150,
            bbox_inches="tight"
        )

        plt.close()

    # Extract unique variable pairs
    for i in range(len(numeric_cols)):
        for j in range(i + 1, len(numeric_cols)):

            correlation_reports.append({
                "dataset": view,
                "variable_1": numeric_cols[i],
                "variable_2": numeric_cols[j],
                "correlation": corr.iloc[i, j]
            })

pd.DataFrame(correlation_reports).to_csv(
    OUTPUT_DIR / "correlation_summary.csv",
    index=False
)

print("Correlation analysis completed!")

# ------------------------------------------------------------
# 9. COMPLETION
# ------------------------------------------------------------

print("\n================================")
print("CASHFLOW IQ — PHASE 4.1 COMPLETE")
print("================================")

print("Views loaded:", len(data))
print("Output directory:", OUTPUT_DIR)

engine.dispose()


# ============================================================
# CASHFLOW IQ | PHASE 4.1
# ADVANCED PYTHON EDA — DATABASE EXTRACTION & MASTER PROFILING
# ============================================================

import os
import getpass
import warnings
from pathlib import Path

import numpy as np
import pandas as pd

from sqlalchemy import create_engine, inspect, URL, text

warnings.filterwarnings("ignore")

# ------------------------------------------------------------
# 1. DATABASE CONNECTION
# ------------------------------------------------------------

DB_HOST = os.getenv("MYSQL_HOST", "localhost")
DB_PORT = int(os.getenv("MYSQL_PORT", "3306"))
DB_NAME = "cashflow_iq"

DB_USER = os.getenv("MYSQL_USER") or input("MySQL username: ")
DB_PASSWORD = os.getenv("MYSQL_PASSWORD") or getpass.getpass(
    "MySQL password: "
)

engine = create_engine(
    URL.create(
        "mysql+pymysql",
        username=DB_USER,
        password=DB_PASSWORD,
        host=DB_HOST,
        port=DB_PORT,
        database=DB_NAME
    ),
    pool_pre_ping=True
)

# ------------------------------------------------------------
# 2. OUTPUT DIRECTORY
# ------------------------------------------------------------

OUTPUT_DIR = Path(__file__).resolve().parent.parent / "02_eda" / "CashFlow_IQ_Phase_4_1"
OUTPUT_DIR.mkdir(parents=True, exist_ok=True)

# ------------------------------------------------------------
# 3. SOURCE CLASSIFICATION
# ------------------------------------------------------------

CORE_CANDIDATES = [
    "customers",
    "invoices",
    "collection_activity",
    "disputes",
    "dim_date",
    "payments",
    "payment_applications"
]

AP_SOURCES = [
    "ap_supplementary"
]

RESTRICTED_SOURCES = [
    "fli_accounts",
    "fli_sales_invoices",
    "fli_vendor_bills",
    "fli_payments",
    "fli_bank_statements",
    "fli_financial_adjustments"
]

inspector = inspect(engine)

available_tables = set(inspector.get_table_names())

all_candidates = (
    CORE_CANDIDATES
    + AP_SOURCES
    + RESTRICTED_SOURCES
)

source_inventory = pd.DataFrame([
    {
        "table_name": table,
        "source_class": (
            "CORE_AR_CANDIDATE"
            if table in CORE_CANDIDATES
            else "AP_TIMING_ONLY"
            if table in AP_SOURCES
            else "RESTRICTED_DIAGNOSTIC"
        ),
        "availability": (
            "AVAILABLE"
            if table in available_tables
            else "NOT_FOUND"
        )
    }
    for table in all_candidates
])

print("\nSOURCE INVENTORY")
print(source_inventory.to_string(index=False))

source_inventory.to_csv(
    OUTPUT_DIR / "01_source_inventory.csv",
    index=False
)

# ------------------------------------------------------------
# 4. EXTRACT AVAILABLE TABLES
# ------------------------------------------------------------

data = {}

for table in all_candidates:

    if table not in available_tables:
        continue

    print(f"Extracting: {table}")

    data[table] = pd.read_sql(
        text(f"SELECT * FROM `{table}`"),
        engine
    )

print("\nEXTRACTED TABLES")

for name, df in data.items():
    print(f"{name}: {df.shape}")

# ------------------------------------------------------------
# 5. TABLE-LEVEL QUALITY PROFILING
# ------------------------------------------------------------

table_profiles = []

for name, df in data.items():

    pk_columns = inspector.get_pk_constraint(
        name
    ).get("constrained_columns", [])

    table_profiles.append({

        "table_name": name,
        "rows": len(df),
        "columns": len(df.columns),

        "duplicate_rows": int(
            df.duplicated().sum()
        ),

        "missing_cells": int(
            df.isna().sum().sum()
        ),

        "missing_percentage": round(
            df.isna().sum().sum()
            / max(df.size, 1) * 100, 2
        ),

        "primary_key_columns": ", ".join(
            pk_columns
        ),

        "primary_key_nulls": (
            int(df[pk_columns].isna().any(axis=1).sum())
            if pk_columns else None
        ),

        "duplicate_primary_keys": (
            int(df.duplicated(subset=pk_columns).sum())
            if pk_columns else None
        )
    })

table_profile = pd.DataFrame(table_profiles)

table_profile.to_csv(
    OUTPUT_DIR / "02_table_quality_profile.csv",
    index=False
)

# ------------------------------------------------------------
# 6. COLUMN-LEVEL PROFILING
# ------------------------------------------------------------

column_profiles = []

for name, df in data.items():

    for col in df.columns:

        s = df[col]

        result = {
            "table_name": name,
            "column_name": col,
            "data_type": str(s.dtype),
            "row_count": len(s),
            "missing_count": int(s.isna().sum()),
            "missing_percentage": round(
                s.isna().mean() * 100, 2
            ),
            "distinct_values": int(s.nunique()),
        }

        if pd.api.types.is_numeric_dtype(s):

            numeric = pd.to_numeric(
                s, errors="coerce"
            ).dropna()

            result.update({

                "minimum": numeric.min()
                    if len(numeric) else np.nan,

                "maximum": numeric.max()
                    if len(numeric) else np.nan,

                "mean": numeric.mean()
                    if len(numeric) else np.nan,

                "median": numeric.median()
                    if len(numeric) else np.nan,

                "negative_count": int(
                    (numeric < 0).sum()
                ),

                "zero_count": int(
                    (numeric == 0).sum()
                ),

                "positive_count": int(
                    (numeric > 0).sum()
                )
            })

        elif (
            pd.api.types.is_datetime64_any_dtype(s)
            or "date" in col.lower()
        ):

            dates = pd.to_datetime(
                s, errors="coerce"
            )

            result.update({

                "earliest_date": dates.min(),

                "latest_date": dates.max(),

                "invalid_date_values": int(
                    (s.notna() & dates.isna()).sum()
                )
            })

        else:

            result["top_value"] = (
                s.mode().iloc[0]
                if not s.mode().empty
                else None
            )

        column_profiles.append(result)

column_profile = pd.DataFrame(column_profiles)

column_profile.to_csv(
    OUTPUT_DIR / "03_column_quality_profile.csv",
    index=False
)

# ------------------------------------------------------------
# 7. NUMERIC OUTLIER PROFILING — IQR METHOD
# ------------------------------------------------------------

outlier_profiles = []

for name, df in data.items():

    for col in df.select_dtypes(
        include=np.number
    ).columns:

        s = df[col].dropna()

        if len(s) < 4:
            continue

        q1 = s.quantile(0.25)
        q3 = s.quantile(0.75)

        iqr = q3 - q1

        lower = q1 - 1.5 * iqr
        upper = q3 + 1.5 * iqr

        outlier_profiles.append({

            "table_name": name,
            "column_name": col,

            "q1": q1,
            "median": s.median(),
            "q3": q3,

            "iqr": iqr,

            "lower_bound": lower,
            "upper_bound": upper,

            "outlier_count": int(
                ((s < lower) | (s > upper)).sum()
            ),

            "outlier_percentage": round(
                ((s < lower) | (s > upper)).mean()
                * 100, 2
            )
        })

outlier_profile = pd.DataFrame(
    outlier_profiles
)

outlier_profile.to_csv(
    OUTPUT_DIR / "04_numeric_outlier_profile.csv",
    index=False
)

# ------------------------------------------------------------
# 8. DATE COLUMN COVERAGE
# ------------------------------------------------------------

date_profiles = []

for name, df in data.items():

    for col in df.columns:

        if (
            "date" not in col.lower()
            and not pd.api.types.is_datetime64_any_dtype(
                df[col]
            )
        ):
            continue

        dates = pd.to_datetime(
            df[col], errors="coerce"
        )

        date_profiles.append({

            "table_name": name,
            "date_column": col,

            "valid_dates": int(dates.notna().sum()),

            "missing_dates": int(
                df[col].isna().sum()
            ),

            "invalid_dates": int(
                (df[col].notna() & dates.isna()).sum()
            ),

            "minimum_date": dates.min(),
            "maximum_date": dates.max()
        })

date_profile = pd.DataFrame(date_profiles)

date_profile.to_csv(
    OUTPUT_DIR / "05_date_coverage_profile.csv",
    index=False
)

# ------------------------------------------------------------
# 9. FINAL EXTRACTION CONTROL
# ------------------------------------------------------------

extraction_summary = pd.DataFrame([

    {
        "metric": "available_tables",
        "value": len(available_tables)
    },

    {
        "metric": "extracted_tables",
        "value": len(data)
    },

    {
        "metric": "total_extracted_rows",
        "value": sum(len(df) for df in data.values())
    },

    {
        "metric": "total_extracted_columns",
        "value": sum(len(df.columns) for df in data.values())
    }

])

extraction_summary.to_csv(
    OUTPUT_DIR / "06_extraction_summary.csv",
    index=False
)

# ------------------------------------------------------------
# 10. DISPLAY RESULTS
# ------------------------------------------------------------

print("\n" + "=" * 65)
print("CASHFLOW IQ — PHASE 4.1 COMPLETED")
print("=" * 65)

print("\nTABLE QUALITY PROFILE")
print(table_profile.to_string(index=False))

print("\nOUTLIER PROFILE")
print(outlier_profile.to_string(index=False))

print("\nDATE COVERAGE")
print(date_profile.to_string(index=False))

print("\nOUTPUT LOCATION:")
print(OUTPUT_DIR.resolve())

engine.dispose()

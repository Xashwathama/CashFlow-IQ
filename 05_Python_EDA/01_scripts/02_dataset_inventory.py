
# ============================================================
# CASHFLOW IQ
# PHASE 4.1 — ADVANCED PYTHON EDA
# TASK 4.1.2 TO 4.1.4
# DATABASE INVENTORY + DATASET LOADING + STRUCTURAL PROFILING
# ============================================================

import importlib
import pandas as pd

from pathlib import Path
from sqlalchemy import text

# ------------------------------------------------------------
# 1. IMPORT DATABASE CONNECTION
# ------------------------------------------------------------

db_module = importlib.import_module("01_database_connection")
engine = db_module.engine

print("\n" + "=" * 70)
print("CASHFLOW IQ - PHASE 4.1")
print("ADVANCED PYTHON DATA INVENTORY")
print("=" * 70)


# ------------------------------------------------------------
# 2. PROJECT DIRECTORIES
# ------------------------------------------------------------

PROJECT_DIR = Path(__file__).resolve().parents[1]

EXTRACTED_DIR = PROJECT_DIR / "02_Loaded_Data"

OUTPUT_DIR = PROJECT_DIR / "03_outputs" / "phase_4_1_profiling"

EXTRACTED_DIR.mkdir(parents=True, exist_ok=True)
OUTPUT_DIR.mkdir(parents=True, exist_ok=True)


# ------------------------------------------------------------
# 3. LIST OF 19 VALIDATED SQL VIEWS
# ------------------------------------------------------------

VIEW_NAMES = [

    # AR / AP VIEWS (8)

    "v_ar_invoice_clean",
    "v_ar_snapshot_20260630",
    "v_ar_customer_summary",
    "v_ar_aging_summary",
    "v_ar_monthly_summary",
    "v_ar_monthly_collections",
    "v_ap_supplementary_clean",
    "v_ap_vendor_summary",

    # FINANCIAL LEDGER VIEWS (11)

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
# 4. CHECK DATABASE AND VIEW AVAILABILITY
# ------------------------------------------------------------

print("\n[STEP 1] CHECKING DATABASE AND SOURCE VIEWS")

with engine.connect() as connection:

    database_name = connection.execute(
        text("SELECT DATABASE()")
    ).scalar()

    mysql_version = connection.execute(
        text("SELECT VERSION()")
    ).scalar()

    existing_views = pd.read_sql(
        text("""
            SELECT TABLE_NAME
            FROM INFORMATION_SCHEMA.TABLES
            WHERE TABLE_SCHEMA = :database_name
            AND TABLE_TYPE = 'VIEW'
        """),
        connection,
        params={"database_name": database_name}
    )

existing_view_names = set(existing_views["TABLE_NAME"])

missing_views = [
    name for name in VIEW_NAMES
    if name not in existing_view_names
]

print("Database:", database_name)
print("MySQL Version:", mysql_version)
print("Expected views:", len(VIEW_NAMES))
print("Available views:", len(VIEW_NAMES) - len(missing_views))

if database_name != "cashflow_iq":
    raise RuntimeError("Incorrect database connection.")

if missing_views:
    raise RuntimeError(
        f"Missing SQL views: {missing_views}"
    )

print("All 19 source views are available.")


# ------------------------------------------------------------
# 5. LOAD ALL 19 DATASETS INTO PANDAS
# ------------------------------------------------------------

print("\n[STEP 2] LOADING ALL DATASETS")

datasets = {}

for view_name in VIEW_NAMES:

    query = text(
        f"SELECT * FROM `{view_name}`"
    )

    df = pd.read_sql_query(
        query,
        engine
    )

    datasets[view_name] = df

    print(
        f"LOADED: {view_name:<38} "
        f"Rows: {len(df):>8,} | "
        f"Columns: {len(df.columns):>3}"
    )


# ------------------------------------------------------------
# 6. VALIDATE DATASET LOADING
# ------------------------------------------------------------

print("\n[STEP 3] VALIDATING DATASET LOADING")

total_rows = sum(
    len(df) for df in datasets.values()
)

print("Expected datasets:", len(VIEW_NAMES))
print("Successfully loaded:", len(datasets))
print("Total rows loaded:", f"{total_rows:,}")

if len(datasets) != 19:
    raise RuntimeError("Dataset loading incomplete.")

assert list(datasets.keys()) == VIEW_NAMES

print("Dataset loading validation passed.")


# ------------------------------------------------------------
# 7. DATASET-LEVEL STRUCTURAL PROFILING
# ------------------------------------------------------------

print("\n[STEP 4] DATASET STRUCTURAL PROFILING")

dataset_summary = []

for name, df in datasets.items():

    dataset_summary.append({

        "view_name": name,

        "rows": df.shape[0],

        "columns": df.shape[1],

        "memory_usage_mb": round(
            df.memory_usage(deep=True).sum()
            / (1024 ** 2),
            3
        ),

        "duplicate_rows": int(
            df.duplicated().sum()
        ),

        "total_missing_values": int(
            df.isna().sum().sum()
        )

    })

dataset_summary = pd.DataFrame(dataset_summary)

print(dataset_summary.to_string(index=False))


# ------------------------------------------------------------
# 8. COLUMN-LEVEL STRUCTURAL PROFILING
# ------------------------------------------------------------

print("\n[STEP 5] COLUMN-LEVEL PROFILING")

column_inventory = []

for name, df in datasets.items():

    for col in df.columns:

        column_inventory.append({

            "view_name": name,

            "column_name": col,

            "data_type": str(df[col].dtype),

            "non_null_count": int(
                df[col].count()
            ),

            "null_count": int(
                df[col].isna().sum()
            ),

            "missing_percentage": round(
                df[col].isna().mean() * 100,
                2
            ),

            "unique_values": int(
                df[col].nunique(dropna=True)
            )

        })

column_inventory = pd.DataFrame(column_inventory)

print(column_inventory.head(20).to_string(index=False))


# ------------------------------------------------------------
# 9. EXPORT ALL DATASETS AS CSV
# ------------------------------------------------------------

print("\n[STEP 6] EXPORTING DATASETS")

for view_name, df in datasets.items():

    file_path = EXTRACTED_DIR / f"{view_name}.csv"

    df.to_csv(
        file_path,
        index=False,
        encoding="utf-8-sig"
    )

    print("SAVED:", file_path.name)


# ------------------------------------------------------------
# 10. EXPORT PROFILING REPORTS
# ------------------------------------------------------------

print("\n[STEP 7] EXPORTING PROFILING REPORTS")

dataset_summary.to_csv(
    OUTPUT_DIR / "dataset_structure_summary.csv",
    index=False
)

column_inventory.to_csv(
    OUTPUT_DIR / "column_level_inventory.csv",
    index=False
)

source_inventory = dataset_summary[
    ["view_name", "rows", "columns"]
].copy()

source_inventory.to_csv(
    OUTPUT_DIR / "source_view_inventory.csv",
    index=False
)


# ------------------------------------------------------------
# 11. FINAL SUMMARY
# ------------------------------------------------------------

print("\n" + "=" * 70)
print("PHASE 4.1 — DATA INVENTORY COMPLETED")
print("=" * 70)

print("Database:", database_name)
print("Datasets loaded:", len(datasets))
print("Total rows:", f"{total_rows:,}")
print("Total columns:", len(column_inventory))
print(
    "Total duplicate rows:",
    dataset_summary["duplicate_rows"].sum()
)
print(
    "Total missing values:",
    dataset_summary["total_missing_values"].sum()
)

print("\nEXTRACTED DATA DIRECTORY:")
print(EXTRACTED_DIR)

print("\nPROFILING OUTPUT DIRECTORY:")
print(OUTPUT_DIR)

print("\nGENERATED REPORTS:")

for file in OUTPUT_DIR.iterdir():
    print("-", file.name)

print("\nAll 19 datasets loaded and profiled successfully!")

# Keep datasets available if this module is imported
# from another script in the same Python process.

# ------------------------------------------------------------
# 12. CLOSE DATABASE CONNECTION POOL
# ------------------------------------------------------------

engine.dispose()

print("\nMySQL connection pool closed.")
print("PHASE 4.1 TASK 4.1.2 - 4.1.4 COMPLETED.")

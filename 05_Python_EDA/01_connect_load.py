
# ============================================================
# CASHFLOW IQ
# PHASE 1: MYSQL CONNECTION + DATASET LOADING
# ============================================================

import pandas as pd
from sqlalchemy import create_engine, text
from sqlalchemy.engine import URL
from getpass import getpass
from pathlib import Path

# ------------------------------------------------------------
# 1. DATABASE CONFIGURATION
# ------------------------------------------------------------

DB_HOST = "localhost"
DB_PORT = 3306
DB_USER = input("Enter MySQL username: ").strip()
DB_PASSWORD = getpass("Enter MySQL password: ")
DB_NAME = "cashflow_iq"

# ------------------------------------------------------------
# 2. PROJECT OUTPUT DIRECTORY
# ------------------------------------------------------------

PROJECT_DIR = Path(__file__).resolve().parent

OUTPUT_DIR = PROJECT_DIR / "04_outputs"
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
# 4. CREATE MYSQL CONNECTION
# ------------------------------------------------------------

connection_url = URL.create(
    drivername="mysql+pymysql",
    username=DB_USER,
    password=DB_PASSWORD,
    host=DB_HOST,
    port=DB_PORT,
    database=DB_NAME
)

engine = create_engine(
    connection_url,
    pool_pre_ping=True
)

# ------------------------------------------------------------
# 5. TEST DATABASE CONNECTION
# ------------------------------------------------------------

try:

    with engine.connect() as connection:

        database_name = connection.execute(
            text("SELECT DATABASE()")
        ).scalar()

        mysql_version = connection.execute(
            text("SELECT VERSION()")
        ).scalar()

        print("\n" + "=" * 55)
        print("MYSQL CONNECTION SUCCESSFUL")
        print("=" * 55)

        print("Database:", database_name)
        print("MySQL Version:", mysql_version)

        if database_name != DB_NAME:
            raise RuntimeError(
                f"Expected database {DB_NAME}, "
                f"but connected to {database_name}"
            )

except Exception as error:

    print("\nMYSQL CONNECTION FAILED")
    print("Error:", error)

    engine.dispose()
    raise

# ------------------------------------------------------------
# 6. LOAD ALL SQL VIEWS INTO PANDAS
# ------------------------------------------------------------

datasets = {}

print("\n" + "=" * 55)
print("LOADING DATASETS")
print("=" * 55)

for view_name in VIEW_NAMES:

    try:

        query = text(f"SELECT * FROM `{view_name}`")

        df = pd.read_sql_query(
            query,
            engine
        )

        datasets[view_name] = df

        print(
            f"LOADED: {view_name:<40} "
            f"Shape: {df.shape}"
        )

    except Exception as error:

        print(f"\nFAILED: {view_name}")
        print("Error:", error)

        raise

# ------------------------------------------------------------
# 7. DATASET LOADING VALIDATION
# ------------------------------------------------------------

validation_results = []

print("\n" + "=" * 75)
print("DATASET VALIDATION")
print("=" * 75)

for view_name, df in datasets.items():

    validation_results.append({

        "dataset": view_name,

        "row_count": len(df),

        "column_count": len(df.columns),

        "duplicate_rows": int(df.duplicated().sum()),

        "total_missing_values": int(
            df.isna().sum().sum()
        ),

        "memory_usage_mb": round(
            df.memory_usage(deep=True).sum()
            / (1024 ** 2),
            3
        )
    })

    print(f"\nDATASET: {view_name}")

    print("Rows:", df.shape[0])
    print("Columns:", df.shape[1])

    print("\nColumn names:")
    print(df.columns.tolist())

    print("\nData types:")
    print(df.dtypes)

    print("\nMissing values:")
    print(df.isna().sum())

# ------------------------------------------------------------
# 8. CREATE VALIDATION REPORT
# ------------------------------------------------------------

validation_df = pd.DataFrame(validation_results)

report_path = OUTPUT_DIR / "dataset_loading_report.csv"

validation_df.to_csv(
    report_path,
    index=False
)

# ------------------------------------------------------------
# 9. FINAL SUMMARY
# ------------------------------------------------------------

print("\n" + "=" * 75)
print("PYTHON DATA LOADING COMPLETED")
print("=" * 75)

print("Expected datasets:", len(VIEW_NAMES))
print("Successfully loaded:", len(datasets))

print(
    "Total rows loaded:",
    sum(len(df) for df in datasets.values())
)

print("\nDataset loading report:")
print(validation_df.to_string(index=False))

print("\nReport saved at:")
print(report_path)

print("\nAll datasets are available in the 'datasets' dictionary.")

# Example:
# datasets["v_ar_snapshot_20260630"].head()
# datasets["v_fli_payment_clean"].head()


# ------------------------------------------------------------
# 11. SAVE LOADED DATASETS FOR FUTURE EDA
# ------------------------------------------------------------

DATA_DIR = PROJECT_DIR / "02_Loaded_Data"
DATA_DIR.mkdir(parents=True, exist_ok=True)

for view_name, df in datasets.items():

    file_path = DATA_DIR / f"{view_name}.csv"

    df.to_csv(
        file_path,
        index=False,
        encoding="utf-8-sig"
    )

    print(f"SAVED: {file_path.name}")

print("\nAll 19 datasets saved successfully.")


# ------------------------------------------------------------
# 10. CLOSE DATABASE CONNECTION
# ------------------------------------------------------------

engine.dispose()

print("\nMySQL connection pool closed.")
print("Phase 1 completed successfully.")


from pathlib import Path
import re
import pandas as pd
import numpy as np

PROJECT_ROOT = Path(__file__).resolve().parents[1]
INPUT_DIR = PROJECT_ROOT / "02_Loaded_Data"
OUTPUT_ROOT = PROJECT_ROOT / "03_outputs"

def output_dir(phase, subfolder):
    path = OUTPUT_ROOT / phase / subfolder
    path.mkdir(parents=True, exist_ok=True)
    return path

def load_datasets():
    files = sorted(INPUT_DIR.glob("*.csv"))
    if not files:
        raise FileNotFoundError(f"No CSV extracts found: {INPUT_DIR}")

    datasets = {}
    for file in files:
        try:
            datasets[file.stem] = pd.read_csv(file, low_memory=False)
        except Exception as exc:
            print(f"SKIPPED {file.name}: {exc}")
    return datasets

def normalize_name(value):
    return re.sub(r"[^a-z0-9]+", "_", str(value).lower()).strip("_")

def find_columns(df, keywords):
    found = []
    for col in df.columns:
        name = normalize_name(col)
        if any(k in name for k in keywords):
            found.append(col)
    return found

def first_column(df, keywords, exclude=None):
    exclude = set(exclude or [])
    candidates = find_columns(df, keywords)
    return next((c for c in candidates if c not in exclude), None)

def numeric_columns(df):
    return [
        c for c in df.select_dtypes(include=np.number).columns
        if not normalize_name(c).endswith(("_id", "_code"))
        and normalize_name(c) not in {
            "id", "customer_id", "vendor_id", "invoice_id",
            "payment_id", "account_id", "adjustment_id"
        }
    ]

def date_columns(df):
    exact = {
        "date", "invoice_date", "due_date", "paid_date",
        "payment_date", "issue_date", "transaction_date",
        "adjustment_date", "resolved_date", "dispute_date",
        "promise_to_pay_date", "onboard_date", "onboarding_date",
        "first_invoice_date", "last_invoice_date",
        "first_payment_date", "last_payment_date",
        "first_collection_date", "last_collection_date",
        "snapshot_date", "month_start", "month_end",
        "period_start", "period_end"
    }
    return [
        c for c in df.columns
        if normalize_name(c) in exact
    ]

def safe_datetime(series):
    return pd.to_datetime(series, errors="coerce", format="mixed")

def save_csv(df, folder, filename):
    folder.mkdir(parents=True, exist_ok=True)
    path = folder / filename
    df.to_csv(path, index=False)
    print(f"Saved: {path}")
    return path

def dataset_inventory(datasets):
    rows = []
    for name, df in datasets.items():
        rows.append({
            "dataset": name,
            "rows": len(df),
            "columns": len(df.columns),
            "duplicate_rows": int(df.duplicated().sum()),
            "total_missing_cells": int(df.isna().sum().sum())
        })
    return pd.DataFrame(rows)

def classify_financial_columns(df):
    keywords = ("amount", "balance", "revenue", "cost", "payment",
                "collection", "invoice", "adjustment", "cash")
    return [
        c for c in numeric_columns(df)
        if any(k in normalize_name(c) for k in keywords)
    ]

def print_dataset_summary(datasets):
    print(f"Datasets loaded: {len(datasets)}")
    for name, df in datasets.items():
        print(f"{name}: {df.shape[0]:,} rows × {df.shape[1]} columns")

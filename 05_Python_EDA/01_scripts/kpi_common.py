
from pathlib import Path
import pandas as pd
import numpy as np

PROJECT_ROOT = Path(__file__).resolve().parents[1]
DATA_DIR = PROJECT_ROOT / "02_Loaded_Data"
OUTPUT_ROOT = PROJECT_ROOT / "03_outputs" / "phase_5_kpi_engineering"

AS_OF_DATE = pd.Timestamp("2026-06-30")

def load_view(name):
    path = DATA_DIR / f"{name}.csv"
    if not path.exists():
        raise FileNotFoundError(f"Required extract missing: {path}")
    return pd.read_csv(path, low_memory=False)

def make_output(folder):
    path = OUTPUT_ROOT / folder
    path.mkdir(parents=True, exist_ok=True)
    return path

def save(df, folder, filename):
    path = folder / filename
    df.to_csv(path, index=False)
    print(f"Saved: {path}")
    return path

def parse_date(series):
    return pd.to_datetime(series, errors="coerce", format="mixed")

def require_columns(df, columns, dataset_name):
    missing = [c for c in columns if c not in df.columns]
    if missing:
        raise ValueError(
            f"{dataset_name} is missing required columns: {missing}"
        )

def money(series):
    return pd.to_numeric(series, errors="coerce")

def safe_divide(numerator, denominator):
    if denominator is None or pd.isna(denominator) or denominator == 0:
        return np.nan
    return numerator / denominator

def file_inventory(paths):
    rows = []
    for path in paths:
        if path.exists():
            try:
                df = pd.read_csv(path, low_memory=False)
                rows.append({
                    "file": str(path.relative_to(PROJECT_ROOT)),
                    "status": "AVAILABLE",
                    "rows": len(df),
                    "columns": len(df.columns)
                })
            except Exception as exc:
                rows.append({
                    "file": str(path.relative_to(PROJECT_ROOT)),
                    "status": f"UNREADABLE: {exc}",
                    "rows": None,
                    "columns": None
                })
        else:
            rows.append({
                "file": str(path.relative_to(PROJECT_ROOT)),
                "status": "MISSING",
                "rows": None,
                "columns": None
            })
    return pd.DataFrame(rows)

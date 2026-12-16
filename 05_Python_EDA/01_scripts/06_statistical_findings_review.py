
from eda_common import *

OUT = output_dir("phase_4_1_profiling", "findings_review")
datasets = load_datasets()

missing_rows, numeric_rows, date_rows = [], [], []

for name, df in datasets.items():
    for col in df.columns:
        s = df[col]
        null_pct = s.isna().mean() * 100

        if s.isna().any():
            missing_rows.append({
                "dataset": name,
                "column": col,
                "missing_count": int(s.isna().sum()),
                "missing_percentage": round(null_pct, 2)
            })

    for col in numeric_columns(df):
        s = pd.to_numeric(df[col], errors="coerce").dropna()
        if s.empty:
            continue

        q1, q3 = s.quantile([0.25, 0.75])
        iqr = q3 - q1
        lower, upper = q1 - 1.5 * iqr, q3 + 1.5 * iqr

        numeric_rows.append({
            "dataset": name,
            "column": col,
            "count": len(s),
            "min": s.min(),
            "median": s.median(),
            "mean": s.mean(),
            "max": s.max(),
            "negative_count": int((s < 0).sum()),
            "iqr_lower_bound": lower,
            "iqr_upper_bound": upper,
            "iqr_candidate_count": int(((s < lower) | (s > upper)).sum())
        })

    for col in date_columns(df):
        parsed = safe_datetime(df[col])
        date_rows.append({
            "dataset": name,
            "column": col,
            "non_null_source_values": int(df[col].notna().sum()),
            "parsed_dates": int(parsed.notna().sum()),
            "unparsed_non_null_dates": int(
                (df[col].notna() & parsed.isna()).sum()
            ),
            "earliest_date": parsed.min(),
            "latest_date": parsed.max()
        })

save_csv(pd.DataFrame(missing_rows), OUT, "missingness_review.csv")
save_csv(pd.DataFrame(numeric_rows), OUT, "numeric_distribution_review.csv")
save_csv(pd.DataFrame(date_rows), OUT, "date_coverage_review.csv")
save_csv(dataset_inventory(datasets), OUT, "dataset_quality_summary.csv")

print("Statistical findings review complete.")

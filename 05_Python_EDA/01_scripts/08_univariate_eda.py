
from eda_common import *

OUT = output_dir("phase_4_2_eda", "univariate")
datasets = load_datasets()

numeric_rows, categorical_rows = [], []

for name, df in datasets.items():
    for col in numeric_columns(df):
        s = pd.to_numeric(df[col], errors="coerce").dropna()
        if s.empty:
            continue

        numeric_rows.append({
            "dataset": name,
            "column": col,
            "count": len(s),
            "mean": s.mean(),
            "median": s.median(),
            "std": s.std(),
            "min": s.min(),
            "p25": s.quantile(.25),
            "p75": s.quantile(.75),
            "max": s.max(),
            "skewness": s.skew(),
            "zero_count": int((s == 0).sum()),
            "negative_count": int((s < 0).sum())
        })

    for col in df.select_dtypes(include=["object", "category", "bool"]).columns:
        s = df[col].dropna()
        if s.empty:
            continue

        counts = s.value_counts(dropna=False)
        for category, count in counts.items():
            categorical_rows.append({
                "dataset": name,
                "column": col,
                "category": str(category),
                "frequency": int(count),
                "percentage": round(count / len(s) * 100, 2)
            })

save_csv(pd.DataFrame(numeric_rows), OUT, "numeric_univariate_summary.csv")
save_csv(pd.DataFrame(categorical_rows), OUT, "categorical_frequency_analysis.csv")

print("Univariate EDA complete.")

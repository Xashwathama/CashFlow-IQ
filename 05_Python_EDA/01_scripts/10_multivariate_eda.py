
from eda_common import *

OUT = output_dir("phase_4_2_eda", "multivariate")
datasets = load_datasets()

matrix_rows, segment_rows = [], []

for name, df in datasets.items():
    nums = numeric_columns(df)

    if len(nums) >= 2:
        corr = df[nums].corr(numeric_only=True)
        for col_a in corr.columns:
            for col_b in corr.columns:
                matrix_rows.append({
                    "dataset": name,
                    "variable_1": col_a,
                    "variable_2": col_b,
                    "correlation": corr.loc[col_a, col_b]
                })

    segment_cols = [
        c for c in df.select_dtypes(include=["object", "category"]).columns
        if any(k in normalize_name(c)
               for k in ["segment", "region", "industry", "status", "type"])
        and df[c].nunique(dropna=True) <= 30
    ]

    for segment in segment_cols:
        for measure in nums:
            temp = df[[segment, measure]].copy()
            temp[measure] = pd.to_numeric(temp[measure], errors="coerce")

            summary = temp.groupby(segment, dropna=False)[measure].agg(
                ["count", "mean", "median", "sum", "std"]
            ).reset_index()

            for _, row in summary.iterrows():
                segment_rows.append({
                    "dataset": name,
                    "segment_dimension": segment,
                    "segment_value": str(row[segment]),
                    "measure": measure,
                    "count": row["count"],
                    "mean": row["mean"],
                    "median": row["median"],
                    "sum": row["sum"],
                    "std": row["std"]
                })

save_csv(pd.DataFrame(matrix_rows), OUT, "correlation_matrix_long.csv")
save_csv(pd.DataFrame(segment_rows), OUT, "multivariate_segment_profiles.csv")

print("Multivariate EDA complete.")

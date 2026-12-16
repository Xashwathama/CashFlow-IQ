
from eda_common import *

OUT = output_dir("phase_4_2_eda", "bivariate")
datasets = load_datasets()

correlation_rows, grouped_rows = [], []

for name, df in datasets.items():
    nums = numeric_columns(df)

    # Pairwise correlations
    if len(nums) >= 2:
        corr = df[nums].corr(numeric_only=True)
        for i, col_a in enumerate(nums):
            for col_b in nums[i + 1:]:
                value = corr.loc[col_a, col_b]
                if pd.notna(value):
                    correlation_rows.append({
                        "dataset": name,
                        "variable_1": col_a,
                        "variable_2": col_b,
                        "pearson_correlation": value,
                        "absolute_correlation": abs(value)
                    })

    # Numeric measures by categorical dimensions
    categorical = [
        c for c in df.select_dtypes(include=["object", "category"]).columns
        if df[c].nunique(dropna=True) <= 50
    ]

    for cat in categorical:
        for num in nums:
            temp = df[[cat, num]].copy()
            temp[num] = pd.to_numeric(temp[num], errors="coerce")
            summary = temp.groupby(cat, dropna=False)[num].agg(
                ["count", "mean", "median", "sum"]
            ).reset_index()

            for _, row in summary.iterrows():
                grouped_rows.append({
                    "dataset": name,
                    "dimension": cat,
                    "category": str(row[cat]),
                    "measure": num,
                    "count": row["count"],
                    "mean": row["mean"],
                    "median": row["median"],
                    "sum": row["sum"]
                })

save_csv(pd.DataFrame(correlation_rows), OUT, "numeric_correlations.csv")
save_csv(pd.DataFrame(grouped_rows), OUT, "grouped_numeric_comparisons.csv")

print("Bivariate EDA complete.")

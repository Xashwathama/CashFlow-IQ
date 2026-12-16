
from eda_common import *

OUT = output_dir("phase_4_2_eda", "trend_concentration")
datasets = load_datasets()

trend_rows = []
concentration_rows = []
skipped_rows = []

for name, df in datasets.items():
    date_cols = date_columns(df)
    amount_cols = classify_financial_columns(df)

    if not date_cols:
        skipped_rows.append({
            "dataset": name,
            "analysis": "MONTHLY_TREND",
            "reason": "No recognized date column"
        })

    if not amount_cols:
        skipped_rows.append({
            "dataset": name,
            "analysis": "MONTHLY_TREND",
            "reason": "No recognized numeric financial measure"
        })

    # Monthly trend analysis
    for date_col in date_cols:
        parsed = safe_datetime(df[date_col])

        for amount_col in amount_cols:
            values = pd.to_numeric(df[amount_col], errors="coerce")

            temp = pd.DataFrame({
                "month": parsed.dt.to_period("M").astype("string"),
                "amount": values
            }).dropna()

            if temp.empty:
                continue

            monthly = (
                temp.groupby("month", dropna=True)["amount"]
                .agg(["count", "sum", "mean", "median"])
                .reset_index()
            )

            for _, row in monthly.iterrows():
                trend_rows.append({
                    "dataset": name,
                    "date_column": date_col,
                    "measure": amount_col,
                    "month": str(row["month"]),
                    "record_count": int(row["count"]),
                    "total_amount": row["sum"],
                    "average_amount": row["mean"],
                    "median_amount": row["median"]
                })

    # Customer/vendor concentration
    entity_cols = find_columns(df, ["customer_id", "vendor_id"])

    if not entity_cols:
        skipped_rows.append({
            "dataset": name,
            "analysis": "ENTITY_CONCENTRATION",
            "reason": "No recognized customer/vendor identifier"
        })

    for entity_col in entity_cols:
        for amount_col in amount_cols:
            temp = df[[entity_col, amount_col]].copy()
            temp[amount_col] = pd.to_numeric(
                temp[amount_col], errors="coerce"
            )
            temp = temp.dropna(subset=[entity_col, amount_col])

            if temp.empty:
                continue

            totals = (
                temp.groupby(entity_col)[amount_col]
                .sum()
                .sort_values(ascending=False)
            )

            denominator = totals.sum()

            # Shares are not meaningful with non-positive net totals
            # or negative entity totals.
            if denominator <= 0 or (totals < 0).any():
                skipped_rows.append({
                    "dataset": name,
                    "analysis": "ENTITY_CONCENTRATION",
                    "reason": (
                        f"Unsafe share calculation for {amount_col}: "
                        "non-positive net total or negative entity total"
                    )
                })
                continue

            shares = totals / denominator
            cumulative = shares.cumsum()

            for rank, (entity_value, amount) in enumerate(
                totals.items(), start=1
            ):
                concentration_rows.append({
                    "dataset": name,
                    "entity_column": entity_col,
                    "entity_value": str(entity_value),
                    "measure": amount_col,
                    "rank": rank,
                    "total_amount": amount,
                    "share_percentage": shares.loc[entity_value] * 100,
                    "cumulative_share_percentage":
                        cumulative.loc[entity_value] * 100
                })

save_csv(
    pd.DataFrame(trend_rows),
    OUT,
    "monthly_trend_analysis.csv"
)
save_csv(
    pd.DataFrame(concentration_rows),
    OUT,
    "entity_concentration_analysis.csv"
)
save_csv(
    pd.DataFrame(skipped_rows),
    OUT,
    "trend_concentration_skipped_analysis.csv"
)

print("\nTrend and concentration analysis complete.")
print(f"Monthly trend records: {len(trend_rows)}")
print(f"Concentration records: {len(concentration_rows)}")
print(f"Skipped analyses: {len(skipped_rows)}")

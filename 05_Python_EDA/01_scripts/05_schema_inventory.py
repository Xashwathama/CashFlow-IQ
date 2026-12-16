
from eda_common import *
from datetime import datetime

OUT = output_dir("phase_4_1_profiling", "schema_inventory")
datasets = load_datasets()

schema_rows = []
for name, df in datasets.items():
    for col in df.columns:
        s = df[col]
        schema_rows.append({
            "dataset": name,
            "column": col,
            "pandas_dtype": str(s.dtype),
            "non_null_count": int(s.notna().sum()),
            "null_count": int(s.isna().sum()),
            "null_percentage": round(s.isna().mean() * 100, 2),
            "unique_values": int(s.nunique()),
            "sample_values": " | ".join(
                s.dropna().astype(str).head(3).tolist()
            )
        })

schema = pd.DataFrame(schema_rows)
inventory = dataset_inventory(datasets)

save_csv(schema, OUT, "source_schema_inventory.csv")
save_csv(inventory, OUT, "source_dataset_inventory.csv")

print("\nSchema inventory complete.")
print_dataset_summary(datasets)

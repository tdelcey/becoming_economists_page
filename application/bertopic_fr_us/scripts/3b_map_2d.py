"""2D map of the theses: UMAP of the title embeddings in two dimensions.

Separate from 3_bertopic.py, so that the layout can be changed without fitting
the topics again (a new fit renumbers the topics).
Only the theses of the period of period.yml.
Input : website_data/bertopic_fr_us/embeddings.parquet, corpus.parquet
Output: website_data/bertopic_fr_us/map_2d.parquet (thesis_id, x, y)
Run with a memory cap, beside other jobs:
    systemd-run --user --scope -p MemoryMax=5G python 3b_map_2d.py
"""
from pathlib import Path

import numpy as np
import pandas as pd
import yaml
from umap import UMAP

DATA = Path.home() / "cloud/data/phd_data/website_data/bertopic_fr_us"

period = yaml.safe_load((Path(__file__).parent / "period.yml").read_text())
corpus = pd.read_parquet(DATA / "corpus.parquet")
in_period = corpus.thesis_id[corpus.year.between(period["year_min"], period["year_max"])]
table = pd.read_parquet(DATA / "embeddings.parquet")
table = table[table.thesis_id.isin(in_period)].reset_index(drop=True)
embeddings = table.drop(columns="thesis_id").to_numpy(np.float32)

# stronger repulsion than UMAP's default: the groups more apart
xy = UMAP(n_neighbors=15, n_components=2, metric="cosine", min_dist=0.1,
          repulsion_strength=2.0, random_state=42, low_memory=True).fit_transform(embeddings)

pd.DataFrame({"thesis_id": table.thesis_id, "x": xy[:, 0], "y": xy[:, 1]}).to_parquet(
    DATA / "map_2d.parquet", index=False)

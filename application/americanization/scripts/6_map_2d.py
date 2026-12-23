"""2D maps of the theses: UMAP of the title embeddings in two dimensions.

UMAP links each title to its 15 closest titles, then places the titles on a plane as a
network: linked titles attract each other, the others repel each other. One map of all the
theses.

Input : website_data/americanization/embeddings.parquet
Output: website_data/americanization/map_2d.parquet (thesis_id, repulsion, x, y)
        repulsion: medium (its only value; the column is kept for the scripts that read it)
Run with a memory cap: systemd-run --user --scope -p MemoryMax=10G python 6_map_2d.py
"""
from pathlib import Path

import numpy as np
import pandas as pd
from umap import UMAP

DATA = Path.home() / "cloud/data/phd_data/website_data/americanization"
REPULSION = 2.0  # UMAP's default: 1

table = pd.read_parquet(DATA / "embeddings.parquet")
embeddings = table.drop(columns="thesis_id").to_numpy(np.float32)


xy = UMAP(n_neighbors=15, n_components=2, metric="cosine", min_dist=0.1, init="spectral",
          repulsion_strength=REPULSION, random_state=42, low_memory=True).fit_transform(embeddings)
pd.DataFrame({"thesis_id": table.thesis_id, "repulsion": "medium", "x": xy[:, 0], "y": xy[:, 1]}).to_parquet(
    DATA / "map_2d.parquet", index=False)

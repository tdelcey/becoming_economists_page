"""2D maps of the theses: UMAP of the title embeddings in two dimensions.

UMAP links each title to its 15 closest titles, then places the titles on a plane as a
network: linked titles attract each other, the others repel each other. One map of all the
theses, in three versions, with a weak, medium or strong repulsion (slider of the map in the
post). The weak and strong versions start from the medium one, so that the dense areas keep their
place, and are turned (rotation or reflection, the distances do not change) to look like it.

Input : website_data/americanization/embeddings.parquet
Output: website_data/americanization/map_2d.parquet (thesis_id, repulsion, x, y)
        repulsion: weak, medium, strong
Run with a memory cap: systemd-run --user --scope -p MemoryMax=10G python 6_map_2d.py
"""
from pathlib import Path

import numpy as np
import pandas as pd
from umap import UMAP

DATA = Path.home() / "cloud/data/phd_data/website_data/americanization"
REPULSION = {"medium": 2.0, "weak": 0.5, "strong": 8.0}  # UMAP's default: 1

table = pd.read_parquet(DATA / "embeddings.parquet")
embeddings = table.drop(columns="thesis_id").to_numpy(np.float32)


def layout(vectors, repulsion, start="spectral"):
    return UMAP(n_neighbors=15, n_components=2, metric="cosine", min_dist=0.1, init=start,
                repulsion_strength=repulsion, random_state=42, low_memory=True).fit_transform(vectors)


def turn(xy, target):
    """Centre xy and turn it to be as close as possible to the target (orthogonal Procrustes)."""
    xy, target = xy - xy.mean(axis=0), target - target.mean(axis=0)
    u, _, vt = np.linalg.svd(xy.T @ target)
    return xy @ u @ vt


medium = layout(embeddings, REPULSION["medium"])
maps = []
for repulsion, strength in REPULSION.items():
    xy = medium if repulsion == "medium" else turn(layout(embeddings, strength, start=medium.astype(np.float32)), medium)
    maps.append(pd.DataFrame({"thesis_id": table.thesis_id, "repulsion": repulsion, "x": xy[:, 0], "y": xy[:, 1]}))
    print(repulsion, flush=True)
pd.concat(maps, ignore_index=True).to_parquet(DATA / "map_2d.parquet", index=False)

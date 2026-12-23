"""Vectors of the titles, and their places on a plane.

Model: all-mpnet-base-v2, an English model (all the titles are in English here), also used in Delcey,
Goutsmedt and Truc (2026). It is NOT the model behind the score of economics (a BGE-M3 trained on
labelled theses): with the same model, the topics and the score would agree in part by construction.
Python because sentence-transformers and umap-learn have
no R equivalent; exchange with R by parquet files.

Input : <folder>/topic_titles.parquet
Output: <folder>/embeddings.parquet (thesis_id, d0...d767), map_2d.parquet (thesis_id, x, y)
Run   : python 3_embed_titles.py <phd_data>/website_data/belgium_frontier [<local copy of the model>]   (about 1 minute, CPU)
"""
import sys
from pathlib import Path

import pandas as pd
import torch
import umap
from sentence_transformers import SentenceTransformer

DATA = Path(sys.argv[1])
MODEL = sys.argv[2] if len(sys.argv) > 2 else "sentence-transformers/all-mpnet-base-v2"
torch.set_num_threads(6)  # more threads are slower on this laptop
titles = pd.read_parquet(DATA / "topic_titles.parquet")
model = SentenceTransformer(MODEL, device="cpu")
vectors = model.encode(titles.topic_title.tolist(), batch_size=64, normalize_embeddings=True, show_progress_bar=False)
table = pd.DataFrame(vectors, columns=[f"d{i}" for i in range(vectors.shape[1])])
table.insert(0, "thesis_id", titles.thesis_id)
table.to_parquet(DATA / "embeddings.parquet", index=False)

plane = umap.UMAP(n_neighbors=15, min_dist=0.15, metric="cosine", random_state=42).fit_transform(vectors)
pd.DataFrame({"thesis_id": titles.thesis_id, "x": plane[:, 0], "y": plane[:, 1]}).to_parquet(DATA / "map_2d.parquet", index=False)
print("done", len(titles))

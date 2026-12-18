"""Embeddings of the thesis titles with a multilingual sentence model.

Input : website_data/bertopic_fr_us/corpus.parquet, translations.parquet
Output: website_data/bertopic_fr_us/embeddings.parquet (thesis_id + 768 dimensions)
        website_data/bertopic_fr_us/embeddings_translations.parquet
Run with a memory cap, beside other jobs:
    systemd-run --user --scope -p MemoryMax=5G python 2_embeddings.py
"""
import os
from pathlib import Path

import pandas as pd
import torch
from sentence_transformers import SentenceTransformer

torch.set_num_threads(6)  # leave cores to the other jobs of the machine

DATA = Path.home() / "cloud/data/phd_data/website_data/bertopic_fr_us"
MODEL = "sentence-transformers/paraphrase-multilingual-mpnet-base-v2"

model = SentenceTransformer(MODEL, device="cpu")


def embed(ids, texts, out):
    vectors = model.encode(
        list(texts), batch_size=64, show_progress_bar=True,
        normalize_embeddings=True, convert_to_numpy=True,
    )
    table = pd.DataFrame(vectors, columns=[f"d{i}" for i in range(vectors.shape[1])])
    table.insert(0, "thesis_id", list(ids))
    table.to_parquet(DATA / out, index=False)
    print(f"{out}: {len(table)} titles")


corpus = pd.read_parquet(DATA / "corpus.parquet")
embed(corpus.thesis_id, corpus.title, "embeddings.parquet")

translations = pd.read_parquet(DATA / "translations.parquet")
embed(translations.thesis_id, translations.title_en, "embeddings_translations.parquet")

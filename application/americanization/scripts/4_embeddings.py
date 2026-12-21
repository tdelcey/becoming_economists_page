"""Embeddings of the thesis titles.

Three versions, with the same multilingual model:
- embeddings.parquet           topic_title of every thesis, in English: the main one;
- embeddings_authors.parquet   the English title given by the author of a French thesis,
                               to compare with its machine translation;
- embeddings_original.parquet  the title in the language of the thesis for French theses
                               (English for a thesis written in English): shows what the
                               switch to English alone would do to the measures.
Input : website_data/americanization/topic_titles.parquet
Run on a computer with a GPU (a few minutes), in a folder that holds topic_titles.parquet:
    python 4_embeddings.py <folder> [<local copy of the model>]
"""
import sys
import time
from pathlib import Path

import pandas as pd
import torch
from sentence_transformers import SentenceTransformer

assert torch.cuda.is_available(), "No GPU on this computer"
DATA = Path(sys.argv[1])
MODEL = sys.argv[2] if len(sys.argv) > 2 else "sentence-transformers/paraphrase-multilingual-mpnet-base-v2"
model = SentenceTransformer(MODEL, device="cuda")


def embed(ids, texts, out):
    start = time.time()
    vectors = model.encode(list(texts), batch_size=256, show_progress_bar=False,
                           normalize_embeddings=True, convert_to_numpy=True)
    table = pd.DataFrame(vectors, columns=[f"d{i}" for i in range(vectors.shape[1])])
    table.insert(0, "thesis_id", list(ids))
    table.to_parquet(DATA / out, index=False)
    print(f"{out}: {len(table)} titles, {time.time() - start:.0f} s", flush=True)


titles = pd.read_parquet(DATA / "topic_titles.parquet")
for version, out in {"translated": "embeddings.parquet", "author": "embeddings_authors.parquet",
                     "original": "embeddings_original.parquet"}.items():
    table = titles[titles.version == version]
    embed(table.thesis_id, table.topic_title, out)

"""Embeddings of the French titles and abstracts, for the article on geography.

Why Python: the sentence-embedding models are distributed for the `sentence-transformers` library, which
has no R equivalent. Everything else is done in R.

Input : <folder>/texts.parquet, written by prepare_geography.R (sections 1 to 5).
Output: <folder>/embeddings_<corpus><suffix>.npy (one row per text, float32, unit norm) and
        <folder>/embeddings_<corpus><suffix>_ids.csv (thesis_id of each row), read by section 6 of the same script.
Usage : python embed_texts.py <folder> [model] [suffix] [corpus ...]
        Any environment with pandas, pyarrow and sentence-transformers works.

Choices:
- French texts only: 99% of the theses have a French title, so that the language of a text never plays a role.
- Titles for the whole period; title and abstract together for 1985-2026, when abstracts exist.
- Default model: multilingual-e5-small, small enough for a laptop without GPU (about ten minutes). The
  result on titles is checked with a much larger model, BAAI/bge-m3 (suffix "_bge").
- Six threads: on our laptop, using the 16 logical cores is several times slower.
"""
import sys
import time

import numpy as np
import pandas as pd
import torch
from sentence_transformers import SentenceTransformer

folder = sys.argv[1]
model_name = sys.argv[2] if len(sys.argv) > 2 else "intfloat/multilingual-e5-small"
suffix = sys.argv[3] if len(sys.argv) > 3 else ""
corpora = sys.argv[4:] or ["titles", "abstracts"]

torch.set_num_threads(6)
model = SentenceTransformer(model_name, device="cpu")
model.max_seq_length = 320
# The E5 models expect this prefix for symmetric similarity
prefix = "query: " if "e5" in model_name else ""

texts = pd.read_parquet(f"{folder}/texts.parquet")
for corpus in corpora:
    if corpus == "titles":
        data = texts
        content = data["title"]
    else:
        data = texts[texts["abstract"].notna() & (texts["year"] >= 1985)]
        content = data["title"] + ". " + data["abstract"]
    start = time.time()
    embeddings = model.encode((prefix + content).tolist(), batch_size=32, normalize_embeddings=True)
    np.save(f"{folder}/embeddings_{corpus}{suffix}.npy", embeddings.astype("float32"))
    data[["thesis_id"]].to_csv(f"{folder}/embeddings_{corpus}{suffix}_ids.csv", index=False)
    print(f"{corpus}: {embeddings.shape}, {time.time() - start:.0f} s", flush=True)

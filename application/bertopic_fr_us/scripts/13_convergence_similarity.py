"""Is a French thesis closer to the American theses of its time than to the French
theses of ten years before?

For each French thesis of year t, with v the embedding of its title (unit length):
    sim_us        = mean cosine similarity of v with all American titles of years t-2..t+2
    sim_fr_now    = mean cosine similarity of v with all the other French titles of years t-2..t+2
    sim_fr_before = mean cosine similarity of v with all French titles of years t-12..t-8
    gap_now       = sim_us - sim_fr_now      (closer to American or to French contemporaries?)
    gap_before    = sim_us - sim_fr_before   (closer to the American present or to the French past?)
A mean over all the titles does not depend on the number of titles: no sampling.
(The mean of the cosines is the dot product of v with the mean of the vectors.)

Input : website_data/bertopic_fr_us/corpus.parquet, embeddings.parquet, doc_topic.parquet
Output: website_data/bertopic_fr_us/convergence_similarity.parquet
        (one line per French thesis: year, topic, the three similarities and the two gaps)
Run with a memory cap: systemd-run --user --scope -p MemoryMax=5G python 13_convergence_similarity.py
"""
from pathlib import Path

import numpy as np
import pandas as pd
import yaml

DATA = Path.home() / "cloud/data/phd_data/website_data/bertopic_fr_us"
HERE = Path(__file__).parent
WINDOW, LAG = 2, 10

period = yaml.safe_load((HERE / "period.yml").read_text())
corpus = pd.read_parquet(DATA / "corpus.parquet", columns=["thesis_id", "country", "year"])
corpus = corpus[corpus.year.between(period["year_min"], period["year_max"])]
corpus = corpus.merge(pd.read_parquet(DATA / "doc_topic.parquet"), on="thesis_id")

emb = pd.read_parquet(DATA / "embeddings.parquet")
emb = emb[emb.thesis_id.isin(corpus.thesis_id)]
corpus = corpus.set_index("thesis_id").loc[emb.thesis_id].reset_index()
vectors = emb.drop(columns="thesis_id").to_numpy(np.float32, copy=True)
vectors /= np.linalg.norm(vectors, axis=1, keepdims=True)
del emb

country, year = corpus.country.to_numpy(), corpus.year.to_numpy()


def mean_vector(pool_mask):
    """Mean of the unit vectors of a pool (None if the pool is empty)."""
    return vectors[pool_mask].mean(axis=0) if pool_mask.any() else None


rows = []
for t in np.unique(year[country == "France"]):
    us_mean = mean_vector((country == "United States") & (np.abs(year - t) <= WINDOW))
    fr_mean = mean_vector((country == "France") & (np.abs(year - (t - LAG)) <= WINDOW))
    if us_mean is None or fr_mean is None:
        continue
    theses = np.flatnonzero((country == "France") & (year == t))
    # French contemporaries: the sum of their vectors, minus the thesis itself
    fr_now = (country == "France") & (np.abs(year - t) <= WINDOW)
    fr_now_sum, fr_now_n = vectors[fr_now].sum(axis=0), fr_now.sum()
    sim_fr_now = (vectors[theses] @ fr_now_sum - 1) / (fr_now_n - 1)
    rows.append(pd.DataFrame({
        "thesis_id": corpus.thesis_id.to_numpy()[theses], "year": t,
        "topic": corpus.topic_all.to_numpy()[theses],
        "sim_us": vectors[theses] @ us_mean, "sim_fr_now": sim_fr_now,
        "sim_fr_before": vectors[theses] @ fr_mean,
    }))

result = pd.concat(rows, ignore_index=True)
result["gap_now"] = result.sim_us - result.sim_fr_now
result["gap_before"] = result.sim_us - result.sim_fr_before
result.to_parquet(DATA / "convergence_similarity.parquet", index=False)
print(result.assign(decade=lambda d: d.year // 10 * 10)
      .groupby("decade")[["sim_us", "sim_fr_now", "sim_fr_before", "gap_now", "gap_before"]].mean().round(3))

"""Proximity of each thesis to the theses of the other country.

For each thesis, among all the theses of the same period of five years (both countries,
the thesis itself left out), we look at the titles closest to its own: cosine similarity of
the embeddings. All the theses are used. As there are more American theses, each country
counts for one half: a title of country c weighs 1 / (number of theses of c). We go through
the titles from the closest to the farthest until they gather SHARE of the total weight.
Score: part of this weight that comes from the other country. 50% if the titles of the two
countries are mixed, 0% if the closest titles all come from the country of the thesis.

Two versions of the French titles (4_embeddings.py): translated into English (the main
one), and in the language of the thesis (original).

Input : website_data/americanization/corpus.parquet, embeddings.parquet, embeddings_original.parquet
Output: website_data/americanization/proximity.parquet
        (version, thesis_id, country, period, share_other)
"""
from pathlib import Path

import numpy as np
import pandas as pd

DATA = Path.home() / "cloud/data/phd_data/website_data/americanization"
SHARE = 0.02
CHUNK = 1000

corpus = pd.read_parquet(DATA / "corpus.parquet", columns=["thesis_id", "country", "year"])
corpus["period"] = (corpus.year // 5 * 5).clip(upper=2020)  # 2025 with 2020-2024


def read_vectors(name):
    table = pd.read_parquet(DATA / name)
    return pd.Series(range(len(table)), index=table.thesis_id), table.drop(columns="thesis_id").to_numpy(np.float32)


main_index, main = read_vectors("embeddings.parquet")
results = []
for version, (index, vectors) in {"translated": (main_index, main),
                                  "original": read_vectors("embeddings_original.parquet")}.items():
    for period, group in corpus.groupby("period"):
        fr = group.thesis_id[group.country == "France"].to_numpy()
        us = group.thesis_id[group.country == "United States"].to_numpy()
        x = np.vstack([vectors[index[fr]], main[main_index[us]]])
        american = np.arange(len(x)) >= len(fr)
        score = np.empty(len(x))
        for start in range(0, len(x), CHUNK):
            rows = np.arange(start, min(start + CHUNK, len(x)))
            similarity = x[rows] @ x.T
            similarity[np.arange(len(rows)), rows] = -2  # the thesis itself comes last
            closest = np.argsort(-similarity, axis=1)
            own = american[rows][:, None]
            # weight of each title, the thesis itself not counted in its own country
            n_us = len(us) - own.astype(int)
            n_fr = len(fr) - (~own).astype(int)
            is_us = american[closest]
            weight = np.where(is_us, 0.5 / n_us, 0.5 / n_fr)
            total = weight.cumsum(axis=1)
            other = np.where(is_us != own, weight, 0).cumsum(axis=1)
            last = (total < SHARE).sum(axis=1)  # first title that reaches SHARE
            score[rows] = other[np.arange(len(rows)), last] / total[np.arange(len(rows)), last]
        results.append(pd.DataFrame({"version": version, "thesis_id": np.concatenate([fr, us]), "period": period,
                                     "country": np.where(american, "United States", "France"), "share_other": score}))

result = pd.concat(results, ignore_index=True)
result.to_parquet(DATA / "proximity.parquet", index=False)
print(result.groupby(["period", "version", "country"]).share_other.mean().unstack([1, 2]).round(3))

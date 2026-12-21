"""Topics of the French and American thesis titles: Leiden on the network of the titles.

Network: each title is linked to its 15 closest titles (cosine of the embeddings), with the
weights of UMAP. It is the network drawn by 6_map_2d.py, before it is flattened on a plane.
Leiden looks for groups of titles with many links between them. The resolution sets how
fine the groups are: three levels, broad, medium and fine. Groups of fewer than 100 theses
are merged: their titles go to the group whose mean vector is the closest.

A new run can renumber the topics: topic_labels.csv must then be written again.

Input : website_data/americanization/topic_titles.parquet, embeddings.parquet,
        embeddings_authors.parquet; stopwords.txt
Output: website_data/americanization/
        - doc_topic.parquet     one line per thesis: topic at each level (broad, medium, fine)
        - topics.parquet        level, topic, size, words (highest class-based tf-idf)
        - translation_topic.parquet  for the French theses with an English title given by the
                                author: fine topic of this title (the most frequent among its
                                15 closest titles, the thesis itself left out)
Run with a memory cap: systemd-run --user --scope -p MemoryMax=10G python 7_leiden.py
"""
from pathlib import Path

import igraph as ig
import leidenalg
import numpy as np
import pandas as pd
import scipy.sparse as sp
from sklearn.feature_extraction.text import CountVectorizer
from umap.umap_ import fuzzy_simplicial_set

DATA = Path.home() / "cloud/data/phd_data/website_data/americanization"
HERE = Path(__file__).parent
SEED = 42
NEIGHBOURS = 15
RESOLUTIONS = {"broad": 0.35, "medium": 1.2, "fine": 6.2}
MIN_SIZE = 100

table = pd.read_parquet(DATA / "embeddings.parquet")
ids, vectors = table.thesis_id, table.drop(columns="thesis_id").to_numpy(np.float32)
titles = pd.read_parquet(DATA / "topic_titles.parquet").query("version == 'translated'").set_index("thesis_id").topic_title.loc[ids]

links = fuzzy_simplicial_set(vectors, NEIGHBOURS, np.random.RandomState(SEED), "cosine")[0].tocoo()
once = links.row < links.col
network = ig.Graph(n=len(ids), edges=np.c_[links.row[once], links.col[once]])

vectorizer = CountVectorizer(stop_words=(HERE / "stopwords.txt").read_text(encoding="utf-8").split(),
                             ngram_range=(1, 2), min_df=5, token_pattern=r"(?u)\b[^\W\d_]{3,}\b")
counts = vectorizer.fit_transform(titles)
vocabulary = vectorizer.get_feature_names_out()


def merge_small(topic):
    size = np.bincount(topic)
    large = np.flatnonzero(size >= MIN_SIZE)
    means = np.stack([vectors[topic == k].mean(axis=0) for k in large])
    means /= np.linalg.norm(means, axis=1, keepdims=True)
    small = size[topic] < MIN_SIZE
    topic = topic.copy()
    topic[small] = large[(vectors[small] @ means.T).argmax(axis=1)]
    print(f"  {len(large)} topics, {small.sum()} theses of small groups merged", flush=True)
    return topic


def top_words(topic, n=10):
    by_topic = (sp.csr_matrix((np.ones(len(topic)), (topic, np.arange(len(topic))))) @ counts).toarray()
    weight = by_topic / by_topic.sum(axis=1, keepdims=True) * np.log(1 + by_topic.sum() / len(by_topic) / by_topic.sum(axis=0))
    return [", ".join(vocabulary[np.argsort(-w)[:n]]) for w in weight]


doc_topic, topics = pd.DataFrame({"thesis_id": ids}), []
for level, resolution in RESOLUTIONS.items():
    print(level, flush=True)
    partition = leidenalg.find_partition(network, leidenalg.RBConfigurationVertexPartition, weights=links.data[once],
                                         resolution_parameter=resolution, seed=SEED, n_iterations=5)
    topic = merge_small(np.array(partition.membership))
    # topics numbered by size, from 0
    doc_topic[level] = pd.Series(topic).map({k: i for i, k in enumerate(pd.Series(topic).value_counts().index)}).to_numpy()
    size = doc_topic[level].value_counts().sort_index()
    topics.append(pd.DataFrame({"level": level, "topic": size.index, "size": size.to_numpy(), "words": top_words(doc_topic[level].to_numpy())}))
doc_topic.to_parquet(DATA / "doc_topic.parquet", index=False)
pd.concat(topics, ignore_index=True).to_parquet(DATA / "topics.parquet", index=False)

# Test of the translation: topic of the English title given by the author
authors = pd.read_parquet(DATA / "embeddings_authors.parquet")
author_vectors = authors.drop(columns="thesis_id").to_numpy(np.float32)
itself = pd.Series(range(len(ids)), index=ids).loc[authors.thesis_id].to_numpy()
fine = doc_topic.fine.to_numpy()
author_topic = []
for start in range(0, len(authors), 2000):
    similarity = author_vectors[start:start + 2000] @ vectors.T
    similarity[np.arange(len(similarity)), itself[start:start + 2000]] = -2
    closest = np.argpartition(-similarity, NEIGHBOURS, axis=1)[:, :NEIGHBOURS]
    author_topic += [np.bincount(fine[row]).argmax() for row in closest]
pd.DataFrame({"thesis_id": authors.thesis_id, "fine": author_topic}).to_parquet(DATA / "translation_topic.parquet", index=False)
print(f"same topic for the translation and the author's title: {np.mean(np.array(author_topic) == fine[itself]):.1%}")

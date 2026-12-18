"""Topics of the French and American thesis titles with BERTopic.

Only the theses of the period of period.yml.
Input : website_data/bertopic_fr_us/corpus.parquet, embeddings.parquet,
        translations.parquet, embeddings_translations.parquet; stopwords.txt
Output: website_data/bertopic_fr_us/
        - doc_topic.parquet     one line per thesis: topic (HDBSCAN, -1 = outlier),
                                topic_all (outliers given their nearest topic)
        - topics.parquet        one line per topic: size and top words
        - translation_topic.parquet  topic of the English translation of French titles
Run with a memory cap, beside other jobs:
    systemd-run --user --scope -p MemoryMax=5G python 3_bertopic.py
"""
from pathlib import Path

import numpy as np
import yaml
import pandas as pd
from bertopic import BERTopic
from bertopic.representation import MaximalMarginalRelevance
from hdbscan import HDBSCAN
from sklearn.feature_extraction.text import CountVectorizer
from umap import UMAP

DATA = Path.home() / "cloud/data/phd_data/website_data/bertopic_fr_us"
HERE = Path(__file__).parent
SEED = 42


def read_embeddings(name):
    table = pd.read_parquet(DATA / name)
    return table.thesis_id.to_numpy(), table.drop(columns="thesis_id").to_numpy(np.float32)


period = yaml.safe_load((HERE / "period.yml").read_text())
corpus = pd.read_parquet(DATA / "corpus.parquet")
corpus = corpus[corpus.year.between(period["year_min"], period["year_max"])].reset_index(drop=True)
ids, embeddings = read_embeddings("embeddings.parquet")
keep = np.isin(ids, corpus.thesis_id)
ids, embeddings = ids[keep], embeddings[keep]
assert (ids == corpus.thesis_id.to_numpy()).all()
docs = corpus.title.tolist()

stopwords = (HERE / "stopwords.txt").read_text(encoding="utf-8").split()

model = BERTopic(
    umap_model=UMAP(n_neighbors=15, n_components=5, min_dist=0.0, metric="cosine",
                    random_state=SEED, low_memory=True),
    hdbscan_model=HDBSCAN(min_cluster_size=80, min_samples=10, metric="euclidean",
                          cluster_selection_method="eom", prediction_data=True),
    # words of the topics: unigrams and bigrams, French and English stopwords removed
    vectorizer_model=CountVectorizer(stop_words=stopwords, ngram_range=(1, 2), min_df=5,
                                     token_pattern=r"(?u)\b[^\W\d_]{3,}\b"),
    representation_model=MaximalMarginalRelevance(diversity=0.3),
    top_n_words=10,
    language="multilingual",  # keeps accents and apostrophes in the topic words
    verbose=True,
)
topics, _ = model.fit_transform(docs, embeddings)

# Every thesis in a topic: outliers go to the topic of their nearest centroid
topics_all = model.reduce_outliers(docs, topics, strategy="embeddings", embeddings=embeddings)

pd.DataFrame({"thesis_id": ids, "topic": topics, "topic_all": topics_all}).to_parquet(
    DATA / "doc_topic.parquet", index=False)

info = model.get_topic_info()
topic_table = pd.DataFrame({
    "topic": info.Topic,
    "size": info.Count,
    "words": [", ".join(w for w, _ in model.get_topic(t)) for t in info.Topic],
})
topic_table.to_parquet(DATA / "topics.parquet", index=False)
print(f"{(topic_table.topic >= 0).sum()} topics, {np.mean(np.array(topics) == -1):.1%} outliers")

# Language test: topic of the English translation of the French titles
t_ids, t_embeddings = read_embeddings("embeddings_translations.parquet")
keep = np.isin(t_ids, corpus.thesis_id)
t_ids, t_embeddings = t_ids[keep], t_embeddings[keep]
t_docs = pd.read_parquet(DATA / "translations.parquet").set_index("thesis_id").loc[t_ids, "title_en"].tolist()
t_topics, _ = model.transform(t_docs, t_embeddings)
t_all = model.reduce_outliers(t_docs, t_topics, strategy="embeddings", embeddings=t_embeddings)
pd.DataFrame({"thesis_id": t_ids, "topic": t_topics, "topic_all": t_all}).to_parquet(
    DATA / "translation_topic.parquet", index=False)

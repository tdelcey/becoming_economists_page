# Topics of the titles: Leiden on the network of the closest titles, at three levels
#
# Method: each title is linked to its 15 closest titles (cosine of the vectors of 3_embed_titles.py),
#   and Leiden looks for groups with many links between them. The resolution sets how fine the
#   groups are. Groups of fewer than `min_size` theses go to the topic whose mean vector is closest.
#   It is the method of the post on Americanization, here in R (igraph). HDBSCAN, the usual choice
#   of BERTopic, was tried first: it puts nearly all the theses in one group, as the titles of one
#   discipline form a continuous cloud.
# The score of economics is NOT used here: it is only compared with the topics afterwards.
#
# Also computed: for each thesis, its 15 closest titles, and the share of them with a score of at
# least 0.9 ("surroundings"). It does not depend on any grouping.
#
# Input : corpus.parquet, topic_titles.parquet, embeddings.parquet; stopwords.txt
# Output: doc_topic.parquet (thesis_id, broad, medium, fine, surroundings)
#         topics.parquet (level, topic, size, words)
#         stability.parquet (level, seed, n_topics, ari): the same grouping with other random starts
# A new run can renumber the topics: check topic_labels.csv, which names those of the medium level.

source(here::here("paths_and_packages.R"))
pacman::p_load(arrow, igraph, Matrix)
website_data_path <- here(data_path, "website_data", "belgium_frontier")
post_path <- here("application", "belgium_frontier")

n_neighbours <- 15
resolutions <- c(broad = 0.6, medium = 1.9, fine = 5)
min_size <- 25

corpus <- read_parquet(here(website_data_path, "corpus.parquet"))
embeddings <- read_parquet(here(website_data_path, "embeddings.parquet"))
corpus <- corpus[match(embeddings$thesis_id, corpus$thesis_id), ]
titles <- read_parquet(here(website_data_path, "topic_titles.parquet"))
titles <- titles$topic_title[match(embeddings$thesis_id, titles$thesis_id)]
vectors <- as.matrix(select(embeddings, -thesis_id))

# Closest titles ----
similarity <- tcrossprod(vectors)
diag(similarity) <- -Inf
closest <- t(apply(similarity, 1, \(s) order(s, decreasing = TRUE)[seq_len(n_neighbours)]))
surroundings <- rowMeans(matrix(corpus$score[closest] >= 0.9, ncol = n_neighbours))

links <- tibble(from = rep(seq_len(nrow(closest)), n_neighbours), to = as.vector(closest)) %>%
  mutate(weight = similarity[cbind(from, to)], a = pmin(from, to), b = pmax(from, to)) %>%
  # a link is stronger when each title is among the closest of the other
  summarise(weight = sum(weight), .by = c(a, b))
network <- graph_from_data_frame(links, directed = FALSE, vertices = tibble(name = seq_len(nrow(closest))))

# Groups ----
find_topics <- function(resolution, seed) {
  set.seed(seed)
  topic <- membership(cluster_leiden(network, objective_function = "modularity", weights = E(network)$weight,
                                     resolution = resolution, n_iterations = 10)) %>% as.integer()
  size <- tabulate(topic)
  large <- which(size >= min_size)
  centres <- t(sapply(large, \(k) colMeans(vectors[topic == k, , drop = FALSE])))
  centres <- centres / sqrt(rowSums(centres^2))
  small <- !topic %in% large
  if (any(small)) topic[small] <- large[max.col(vectors[small, , drop = FALSE] %*% t(centres))]
  # numbered by size
  as.integer(fct_infreq(factor(topic)))
}
runs <- map(resolutions, \(r) map(1:10, \(seed) find_topics(r, seed)))
doc_topic <- map(runs, 1) %>% as_tibble() %>% mutate(thesis_id = embeddings$thesis_id, .before = 1) %>% mutate(surroundings = surroundings)

stability <- imap(runs, \(r, level) tibble(level = level, seed = seq_along(r), n_topics = map_int(r, max),
                                           ari = map_dbl(r, \(x) compare(x, r[[1]], method = "adjusted.rand")))) %>% list_rbind()

# Words of the topics: class-based tf-idf, as in BERTopic ----
stop_words <- read_lines(here(post_path, "scripts", "stopwords.txt"))
tokens <- tibble(row = seq_along(titles), text = str_to_lower(titles)) %>%
  mutate(word = str_extract_all(text, "[\\p{L}]{3,}")) %>%
  select(row, word) %>% unnest(word) %>%
  filter(!word %in% stop_words) %>% distinct()
top_words <- function(topic, n_words = 12) {
  tokens %>% mutate(topic = topic[row]) %>% count(topic, word) %>%
    mutate(total = sum(n), .by = word) %>% filter(total >= 4) %>%
    mutate(share = n / sum(n), .by = topic) %>%
    mutate(weight = share * log(1 + sum(n) / n_distinct(topic) / total)) %>%
    slice_max(weight, n = n_words, with_ties = FALSE, by = topic) %>%
    summarise(words = str_c(word, collapse = ", "), .by = topic)
}
topics <- map(names(resolutions), \(level) {
  tibble(topic = doc_topic[[level]]) %>% count(topic, name = "size") %>%
    left_join(top_words(doc_topic[[level]]), by = "topic") %>% mutate(level = level, .before = 1)
}) %>% list_rbind()

write_parquet(doc_topic, here(website_data_path, "doc_topic.parquet"))
write_parquet(topics, here(website_data_path, "topics.parquet"))
write_parquet(stability, here(website_data_path, "stability.parquet"))
stability %>% summarise(topics = str_c(range(n_topics), collapse = "-"), ari = mean(ari[seed > 1]), .by = level) %>%
  pwalk(\(level, topics, ari) cli_alert_info("{level}: {topics} topics, adjusted Rand index between random starts {round(ari, 2)}"))

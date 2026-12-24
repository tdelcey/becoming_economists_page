#################### Belgium and France: topics of the recent theses of the two countries ####################

#' Purpose: group the theses of the two countries defended since 2010 by subject, to compare the subjects on which
#'   Belgian economists sit on French juries with the subjects of the Belgian theses.
#' Input  : the vectors of the titles (phd_data/intermediate_data/embeddings/, computed once for all the countries by
#'   pipeline/embeddings/ in the private repository, model BAAI/bge-m3); the final tables of the two databases;
#'   stopwords.txt and topic_labels.csv (this folder).
#' Output : in website_data/belgium_france/
#'   - doc_topic.parquet: thesis_id, country, year, topic, belgian_neighbours
#'   - topics.parquet   : topic, size, words and closest titles, to name the topics in topic_labels.csv
#' Main choices:
#'   - One title per thesis: the English one when it exists (98% of the French theses since 2010, 91% of the Belgian ones),
#'     else the main one. The model reads all languages, but French titles are a little closer to other French titles
#'     (69% of the 15 closest, 50% expected): with English titles, the two countries can be compared.
#'   - Leiden on the network of the 15 closest titles, as in the other posts, at a level that gives large topics:
#'     there are only about 270 French theses with a Belgian member of the jury.
#'   - `belgian_neighbours`: share of Belgian theses among the 30 closest titles of a French thesis. A measure of
#'     "Belgian subject" that does not depend on the topics.
#' A new run can renumber the topics: check topic_labels.csv.

source(here::here("paths_and_packages.R"))
source(here("application", "belgium_france", "functions.R"))
pacman::p_load(igraph)
embeddings_path <- here(intermediate_data_path, "embeddings")
n_neighbours <- 15
resolution <- as.numeric(Sys.getenv("RESOLUTION", "1.6"))
min_size <- 100

# Titles and vectors ----
countries <- c("FR", "BE")
kept <- map(countries, \(x) readRDS(here(intermediate_data_path, x, "cleaned_tables", "thesis_metadata.rds")) %>% as_tibble() %>%
  filter(preferred_record, year_defence >= 2010) %>% transmute(country = x, thesis_id)) %>% list_rbind()
titles <- read_parquet(here(embeddings_path, "titles.parquet")) %>% semi_join(kept, by = c("country", "thesis_id")) %>%
  # fields that only say that there is no title in English
  filter(!str_detect(title, regex("^not? english title available|^titre en .* non disponible", ignore_case = TRUE))) %>%
  arrange(thesis_id, desc(language %in% "en"), desc(main)) %>% distinct(country, thesis_id, .keep_all = TRUE)
vectors <- open_dataset(here(embeddings_path, "bge-m3")) %>% filter(text_id %in% titles$text_id) %>% collect()
if (any(!titles$text_id %in% vectors$text_id)) cli_abort("Titles without a vector: run pipeline/embeddings/ again (private repository).")
vectors <- as.matrix(select(vectors, -text_id))[match(titles$text_id, vectors$text_id), ]
print(count(titles, country, english = language %in% "en"))

# Closest titles ----
similarity <- tcrossprod(vectors)
diag(similarity) <- -Inf
closest <- t(apply(similarity, 1, \(s) order(s, decreasing = TRUE)[1:30]))
belgian_neighbours <- rowMeans(matrix(titles$country[closest] == "BE", ncol = 30))
near <- closest[, seq_len(n_neighbours)]
links <- tibble(from = rep(seq_len(nrow(near)), n_neighbours), to = as.vector(near)) %>%
  mutate(weight = similarity[cbind(from, to)], a = pmin(from, to), b = pmax(from, to)) %>%
  summarise(weight = sum(weight), .by = c(a, b)) # stronger when each title is among the closest of the other
network <- graph_from_data_frame(links, directed = FALSE, vertices = tibble(name = seq_len(nrow(near))))

# Groups; those of fewer than `min_size` theses go to the closest topic ----
find_topics <- function(resolution, seed, min_size) {
  set.seed(seed)
  topic <- as.integer(membership(cluster_leiden(network, objective_function = "modularity", weights = E(network)$weight, resolution = resolution, n_iterations = 10)))
  large <- which(tabulate(topic) >= min_size)
  centres <- t(sapply(large, \(k) colMeans(vectors[topic == k, , drop = FALSE])))
  small <- !topic %in% large
  if (any(small)) topic[small] <- large[max.col(vectors[small, , drop = FALSE] %*% t(centres / sqrt(rowSums(centres^2))))]
  as.integer(fct_infreq(factor(topic))) # numbered by size
}
topic <- find_topics(resolution, 1, min_size)
other_starts <- map_dbl(2:6, \(seed) compare(find_topics(resolution, seed, min_size), topic, method = "adjusted.rand"))
cli_alert_info("{max(topic)} topics; adjusted Rand index with other random starts: {round(mean(other_starts), 2)}")

# Words (class-based tf-idf) and most central titles of each topic ----
stop_words <- read_lines(here(post_path, "scripts", "stopwords.txt"))
tokens <- tibble(topic, text = str_to_lower(titles$text)) %>% mutate(row = row_number(), word = str_extract_all(text, "[\\p{L}]{3,}")) %>%
  select(row, topic, word) %>% unnest(word) %>% filter(!word %in% stop_words) %>% distinct()
words <- tokens %>% count(topic, word) %>% mutate(total = sum(n), .by = word) %>% filter(total >= 4) %>%
  mutate(weight = n / sum(n) * log(1 + nrow(tokens) / max(tokens$topic) / total), .by = topic) %>%
  slice_max(weight, n = 14, with_ties = FALSE, by = topic) %>% summarise(words = str_c(word, collapse = ", "), .by = topic)
central <- map(seq_len(max(topic)), \(k) {
  own <- which(topic == k)
  tibble(topic = k, titles = str_c(str_trunc(titles$text[own[order(vectors[own, ] %*% colMeans(vectors[own, ]), decreasing = TRUE)[1:5]]], 90), collapse = " | "))
}) %>% list_rbind()
topics <- tibble(topic, country = titles$country) %>% summarise(size = n(), belgian = sum(country == "BE"), .by = topic) %>% arrange(topic) %>%
  left_join(words, by = "topic") %>% left_join(central, by = "topic")

write_parquet(transmute(titles, thesis_id, country, year, topic = .env$topic, belgian_neighbours = .env$belgian_neighbours), here(website_data_path, "doc_topic.parquet"))
write_parquet(topics, here(website_data_path, "topics.parquet"))
labels <- read_csv(here(post_path, "topic_labels.csv"), show_col_types = FALSE)
if (!identical(labels$first_word, str_extract(topics$words, "^[^,]+"))) cli_warn("The topics have changed: check {.file topic_labels.csv}.")
pwalk(topics, \(topic, size, belgian, words, titles) cat(glue("{topic} ({size}, BE {belgian}): {words}\n     {titles}"), "\n"))

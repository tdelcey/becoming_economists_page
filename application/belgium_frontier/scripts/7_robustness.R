# Does the frontier pass between the topics or through them? The same question asked in other ways
#
# A topic is "inside" economics if at least 80% of its theses meet the criterion, "outside" if at
# most 20% do, and "mixed" otherwise. The thresholds were set after a pilot with other vectors and
# before running the topics of the post.
# The claim of the post (the frontier passes through the topics) holds if most theses are in mixed
# topics whatever the grouping, the corpus and the criterion. The checks answer four objections:
# - it depends on the number of topics: three levels of Leiden, and an STM with 20, 35 and 50;
# - it depends on the vectors: the STM only knows the words;
# - the score is noisy, and noise alone mixes the topics: same measure without the theses with a
#   score between 0.1 and 0.9, and with two criteria that do not use the score (rules, faculty);
# - the score reads the abstract and the topics only the title: same measure without ULB and
#   Antwerp, which give no abstract.
#
# Second part: how well do we find the theses with a score of at least 0.9 from the topic alone, from
# the 15 closest titles, and from a model trained on the title vectors (penalised logistic
# regression, cross-validation in 5 parts)? Measured by the AUC: the chance that a thesis above 0.9
# is ranked before a thesis below 0.9 (0.5 = at random). The AUC of the topics is computed on
# the theses that define the shares, which favours it slightly.
#
# Input : corpus.parquet, doc_topic.parquet, stm.rds, embeddings.parquet
# Output: robustness.parquet, prediction.parquet

source(here::here("paths_and_packages.R"))
source(here("application", "belgium_frontier", "functions.R"))
pacman::p_load(glmnet)

theses <- read_corpus() %>%
  inner_join(read_parquet(here(website_data_path, "doc_topic.parquet")), by = "thesis_id") %>%
  mutate(faculty_known = known_faculty(faculty))
stm <- readRDS(here(website_data_path, "stm.rds"))
# STM: a title goes to its main topic (titles without enough words, or without a year, have none)
for (k in names(stm$theta)) theses[[str_c("stm_", k)]] <- max.col(stm$theta[[k]])[match(theses$thesis_id, stm$thesis_id)]

#: 1) Topics inside, outside and mixed -----
measure <- function(data, grouping, criterion) {
  d <- tibble(topic = factor(data[[grouping]]), kept = as.numeric(data[[criterion]])) %>% drop_na()
  shares <- d %>% summarise(n = n(), share = mean(kept), .by = topic)
  tibble(criterion = criterion, theses = nrow(d), topics = nrow(shares),
         inside = sum(shares$n[shares$share >= 0.8]) / nrow(d), outside = sum(shares$n[shares$share <= 0.2]) / nrow(d),
         mixed = 1 - inside - outside, r2 = summary(lm(kept ~ topic, d))$adj.r.squared)
}
checks <- tribble(
  ~check, ~grouping, ~data,
  "Main topics", "medium", theses,
  "Fewer topics", "broad", theses,
  "More topics", "fine", theses,
  "STM, 20 topics", "stm_20", theses,
  "STM, 35 topics", "stm_35", theses,
  "STM, 50 topics", "stm_50", theses,
  "Main topics, without the scores between 0.1 and 0.9", "medium", filter(theses, score < 0.1 | score >= 0.9),
  "Main topics, without ULB and Antwerp (no abstracts)", "medium", filter(theses, !university %in% c("ULB", "UAntwerpen"))
)
robustness <- pmap(checks, \(check, grouping, data) {
  map(c("core", "no_rule", "faculty_known"), \(criterion) measure(data, grouping, criterion)) %>% list_rbind() %>% mutate(check = check, .before = 1)
}) %>% list_rbind()

#: 2) Finding the frontier from the title -----
auc <- function(predicted, truth) {
  r <- rank(predicted)
  (sum(r[truth]) - sum(truth) * (sum(truth) + 1) / 2) / sum(truth) / sum(!truth)
}
vectors <- read_parquet(here(website_data_path, "embeddings.parquet"))
vectors <- as.matrix(select(vectors[match(theses$thesis_id, vectors$thesis_id), ], -thesis_id))
set.seed(42)
part <- sample(rep(1:5, length.out = nrow(theses)))
predicted <- numeric(nrow(theses))
for (i in 1:5) {
  model <- glmnet(vectors[part != i, ], theses$core[part != i], family = "binomial", alpha = 0, lambda = c(1, 0.3, 0.1, 0.05))
  predicted[part == i] <- predict(model, vectors[part == i, ], s = 0.05, type = "response")
}
prediction <- tibble(
  source = c("topic", "neighbours", "trained"),
  auc = c(auc(ave(as.numeric(theses$core), theses$medium), theses$core), auc(theses$surroundings, theses$core), auc(predicted, theses$core))
)

write_parquet(robustness, here(website_data_path, "robustness.parquet"))
write_parquet(prediction, here(website_data_path, "prediction.parquet"))
cli_alert_success("Theses in mixed topics: {round(100 * min(robustness$mixed))}% to {round(100 * max(robustness$mixed))}%. AUC: {str_c(prediction$source, ' ', round(prediction$auc, 2), collapse = ', ')}.")

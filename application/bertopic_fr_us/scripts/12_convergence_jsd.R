# Distance between the topics of French and American theses, decade by decade
#
# For each decade, the Jensen-Shannon distance between the distribution of all the
# French theses and of all the American theses across topics. As a reference, the
# distance that chance alone gives with the same numbers of theses: the country
# labels are shuffled within the decade, 200 times.
#
# Input : website_data/bertopic_fr_us/corpus.parquet, doc_topic.parquet
# Output: website_data/bertopic_fr_us/convergence_jsd.parquet
#         (one line per decade: numbers of theses, observed distance, chance distance)

source(here::here("paths_and_packages.R"))
library(arrow)

website_data_path <- here(data_path, "website_data", "bertopic_fr_us")
period <- yaml::read_yaml(here("application", "bertopic_fr_us", "scripts", "period.yml"))

n_shuffle <- 200   # shuffles of the country labels, per decade

theses <- read_parquet(here(website_data_path, "corpus.parquet")) %>%
  filter(between(year, period$year_min, period$year_max)) %>%
  inner_join(read_parquet(here(website_data_path, "doc_topic.parquet")), by = "thesis_id") %>%
  mutate(decade = floor(year / 10) * 10) %>%
  # 1905-1909 goes with the 1910s, so that every decade has enough French theses
  mutate(decade = if_else(decade == 1900, 1910, decade)) %>%
  select(thesis_id, country, decade, topic = topic_all)

topics <- sort(unique(theses$topic))

# Jensen-Shannon distance (base 2, between 0 and 1) between two vectors of topics
js_distance <- function(topic_a, topic_b) {
  p <- tabulate(match(topic_a, topics), length(topics)) / length(topic_a)
  q <- tabulate(match(topic_b, topics), length(topics)) / length(topic_b)
  m <- (p + q) / 2
  kl <- function(x) sum(x[x > 0] * log2(x[x > 0] / m[x > 0]))
  sqrt((kl(p) + kl(q)) / 2)
}

set.seed(42)
decade_distance <- function(decade_theses) {
  is_fr <- decade_theses$country == "France"
  chance <- map_dbl(seq_len(n_shuffle), \(i) {
    shuffled <- sample(is_fr)
    js_distance(decade_theses$topic[shuffled], decade_theses$topic[!shuffled])
  })
  tibble(
    n_fr = sum(is_fr), n_us = sum(!is_fr),
    observed = js_distance(decade_theses$topic[is_fr], decade_theses$topic[!is_fr]),
    chance_mean = mean(chance),
    chance_low = quantile(chance, 0.05), chance_high = quantile(chance, 0.95)
  )
}

convergence_jsd <- theses %>%
  split(.$decade) %>%
  map(decade_distance) %>%
  list_rbind(names_to = "decade") %>%
  mutate(decade = as.integer(decade))

stopifnot(nrow(convergence_jsd) == n_distinct(theses$decade))
write_parquet(convergence_jsd, here(website_data_path, "convergence_jsd.parquet"))
print(convergence_jsd)

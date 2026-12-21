# Overlap between the topics of French and American theses, decade by decade
#
# Morisita's index of overlap (Morisita 1959) between two sets of theses: the
# probability that two theses drawn one in each set have the same topic, divided by the
# mean probability that two theses of the same set have the same topic. 0: no topic in
# common; 1: same distribution. Computed on all the theses; its value does not depend on
# their number. Standard errors: jackknife (index computed again without each thesis).
#
# At each level of the topics (broad, medium, fine). Three comparisons for each decade d: the two countries at the same date; France in d and
# the United States 20 years before; the United States in d and France 20 years before.
# Variants: without the topics about a place (topic_labels.csv), without the topics that
# only name a field, by language of the French theses (in English: since 2000).
#
# Input : website_data/americanization/corpus.parquet, doc_topic.parquet; topic_labels.csv
# Output: website_data/americanization/topic_overlap.parquet
#         (level, variant, decade, comparison, overlap, se, n_fr, n_us)

source(here::here("paths_and_packages.R"))
library(arrow)
website_data_path <- here(data_path, "website_data", "americanization")

theses <- read_parquet(here(website_data_path, "corpus.parquet")) %>%
  inner_join(read_parquet(here(website_data_path, "doc_topic.parquet")), by = "thesis_id") %>%
  pivot_longer(c(broad, medium, fine), names_to = "level", values_to = "topic") %>%
  left_join(read_csv(here("application", "americanization", "topic_labels.csv"), show_col_types = FALSE),
            by = c("level", "topic")) %>%
  mutate(decade = floor(year / 10) * 10,
         french = country == "France",
         in_english = french & thesis_language %in% "en")

variants <- list(
  "All theses" = theses,
  "Without places" = filter(theses, type != "place"),
  "Without fields" = filter(theses, type != "field"),
  "Subjects only" = filter(theses, type == "subject"),
  "In French" = filter(theses, !in_english),
  "In French, without places" = filter(theses, !in_english, type != "place"),
  "In English" = filter(theses, decade >= 2000, !french | in_english),
  "In English, without places" = filter(theses, decade >= 2000, !french | in_english, type != "place")
)

morisita <- function(a, b) {
  same_topic <- function(x) sum(x * (x - 1)) / (sum(x) * (sum(x) - 1))
  2 * sum(a * b) / ((same_topic(a) + same_topic(b)) * sum(a) * sum(b))
}
# Jackknife: all the theses of a topic give the same value when they are left out
jackknife_variance <- function(x, index) {
  topics <- which(x > 0)
  without_one <- map_dbl(topics, \(k) index(replace(x, k, x[k] - 1)))
  center <- weighted.mean(without_one, x[topics])
  (sum(x) - 1) / sum(x) * sum(x[topics] * (without_one - center)^2)
}
overlap_table <- function(a, b) {
  if (anyNA(c(a, b)) || min(sum(a), sum(b)) < 2) return(tibble(overlap = NA_real_, se = NA_real_))
  tibble(overlap = morisita(a, b),
         se = sqrt(jackknife_variance(a, \(x) morisita(x, b)) + jackknife_variance(b, \(x) morisita(a, x))))
}

counts <- variants %>%
  list_rbind(names_to = "variant") %>%
  count(level, variant, decade, country, topic) %>%
  complete(nesting(level, variant, decade), country, topic, fill = list(n = 0)) %>%
  pivot_wider(names_from = country, values_from = n) %>%
  rename(fr = France, us = `United States`)
past <- counts %>%
  mutate(decade = decade + 20) %>%
  rename(past_fr = fr, past_us = us)

topic_overlap <- counts %>%
  left_join(past, by = c("level", "variant", "decade", "topic")) %>%
  group_by(level, variant, decade) %>%
  summarise(result = list(bind_rows(same_date = overlap_table(fr, us),
                                    france_follows = overlap_table(fr, past_us),
                                    us_follows = overlap_table(us, past_fr), .id = "comparison")),
            n_fr = sum(fr), n_us = sum(us), .groups = "drop") %>%
  unnest(result) %>%
  filter(!is.na(overlap))

write_parquet(topic_overlap, here(website_data_path, "topic_overlap.parquet"))
topic_overlap %>%
  mutate(value = paste0(round(overlap, 2), " (", round(se, 3), ")")) %>%
  select(level, variant, comparison, decade, value) %>%
  pivot_wider(names_from = decade, values_from = value) %>%
  as.data.frame() %>%
  print()

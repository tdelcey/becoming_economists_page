# Words of each period, and words of the border, with two definitions of economics
#
# Uses sedimentR (words distinctive of a period, log-likelihood ratio; Guldi 2023):
# - distinctive words of each era, in the wide net and among the theses with a score of at least
#   0.9: do we tell the same story of the discipline with both?
# - words that separate the theses below 0.9 from the others, with the same measure (the two groups
#   take the place of the periods).
# A word is counted once per title. Titles in English (2_topic_titles.R), without the format.
#
# Input : corpus.parquet, topic_titles.parquet
# Output: period_words.parquet (definition, era, term, count, count_reference, score, rank)
#         border_words.parquet (side, term, count, count_reference, score, rank)

source(here::here("paths_and_packages.R"))
source(here("application", "belgium_frontier", "functions.R"))
pacman::p_load(sedimentR)
stop_words <- read_lines(here(post_path, "scripts", "stopwords.txt"))

theses <- read_corpus() %>% filter(!is.na(year)) %>%
  inner_join(read_parquet(here(website_data_path, "topic_titles.parquet")) %>% select(thesis_id, topic_title), by = "thesis_id")

# Simple plural: "firms" and "firm" are one word
singular <- function(x) {
  x %>% str_replace("(?<=[^aeiou])ies$", "y") %>% str_replace("(?<=(ss|sh|ch|x))es$", "") %>% str_replace("(?<=[^sui])s$", "")
}
tokens <- theses %>%
  mutate(token = str_extract_all(str_to_lower(topic_title), "[\\p{L}]{3,}")) %>%
  select(document = thesis_id, token) %>% unnest(token) %>%
  filter(!token %in% stop_words) %>% mutate(token = singular(token)) %>%
  distinct() %>% mutate(count = 1)

starts <- c(1890, 1990, 2000, 2010, 2020)
eras <- c("Before 1990", "1990s", "2000s", "2010s", "2020s")
period_words <- map(c("Wide net" = FALSE, "Score of at least 0.9" = TRUE), \(only_core) {
  kept <- theses %>% filter(core | !only_core) %>% select(document = thesis_id, year)
  periods <- define_periods(kept, breaks = starts, labels = eras)
  period_distinctiveness(filter(tokens, document %in% kept$document), periods, comparison = "all", min_count = 5) %>% as_tibble()
}) %>% list_rbind(names_to = "definition") %>%
  rename(era = period)

# The two sides of the frontier take the place of two periods
sides <- theses %>% transmute(document = thesis_id, year = if_else(core, 1, 0))
border_words <- period_distinctiveness(tokens, define_periods(sides, breaks = c(0, 1), labels = c("Below 0.9", "0.9 and more")),
                                       comparison = "all", min_count = 5) %>%
  as_tibble() %>% rename(side = period)

write_parquet(period_words, here(website_data_path, "period_words.parquet"))
write_parquet(border_words, here(website_data_path, "border_words.parquet"))
cli_alert_success("Words of {n_distinct(period_words$era)} eras and of the two sides of the frontier.")

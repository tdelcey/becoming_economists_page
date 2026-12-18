# Data of the interactive map of the theses (interactive/map.js), in the spirit of the
# map of EE_project (scripts/5_networks/55_networks_page.R): one point per thesis, at its
# place on the map of 3b_map_2d.py, and for each topic what the tooltip shows.
#
# Reads:  website_data/bertopic_fr_us/corpus.parquet, doc_topic.parquet, topics.parquet,
#         map_2d.parquet; topic_labels.csv; scripts/period.yml
# Writes: application/bertopic_fr_us/interactive/map_data.json
#   points: x, y (rounded), topic and country (0 France, 1 United States) of each thesis,
#           in a random order (the order in which they are drawn);
#   topics: label, words, number and share of French and American theses, how French
#           the topic is, place of its label, a few titles of each country.

source(here::here("paths_and_packages.R"))
pacman::p_load(tidyverse, arrow, yaml, jsonlite)

website_data_path <- here(data_path, "website_data", "bertopic_fr_us")
post_path <- here("application", "bertopic_fr_us")
period <- read_yaml(here(post_path, "scripts", "period.yml"))
N_TITLES <- 3 # titles of each country per topic
N_WORDS <- 10 # words per topic

set.seed(1)
theses <- read_parquet(here(website_data_path, "corpus.parquet")) %>%
  filter(between(year, period$year_min, period$year_max)) %>%
  select(thesis_id, country, year, title) %>%
  inner_join(read_parquet(here(website_data_path, "doc_topic.parquet")), by = "thesis_id") %>%
  inner_join(read_parquet(here(website_data_path, "map_2d.parquet")), by = "thesis_id") %>%
  slice_sample(prop = 1) # random drawing order: no country hidden below the other

totals <- count(theses, country)
total_fr <- totals$n[totals$country == "France"]
total_us <- totals$n[totals$country == "United States"]

examples <- theses %>%
  group_by(topic_all, country) %>%
  slice_sample(n = N_TITLES) %>%
  summarise(titles = list(paste0(str_trunc(str_squish(title), 120), " (", year, ")")), .groups = "drop") %>%
  pivot_wider(names_from = country, values_from = titles) %>%
  rename(topic = topic_all, titles_fr = France, titles_us = `United States`)

# place of the label: the thesis closest to the centre of the topic (as on the static map)
label_places <- theses %>%
  group_by(topic = topic_all) %>%
  mutate(distance = (x - median(x))^2 + (y - median(y))^2) %>%
  slice_min(distance, n = 1, with_ties = FALSE) %>%
  ungroup() %>%
  select(topic, label_x = x, label_y = y)

topics <- theses %>%
  count(topic = topic_all, country) %>%
  pivot_wider(names_from = country, values_from = n, values_fill = 0) %>%
  rename(n_fr = France, n_us = `United States`) %>%
  mutate(share_fr = n_fr / total_fr, share_us = n_us / total_us,
         frenchness = share_fr / (share_fr + share_us),
         raw_frenchness = n_fr / (n_fr + n_us)) %>%
  left_join(read_csv(here(post_path, "topic_labels.csv"), show_col_types = FALSE), by = "topic") %>%
  left_join(read_parquet(here(website_data_path, "topics.parquet")) %>% select(topic, words), by = "topic") %>%
  mutate(words = map_chr(str_split(words, "\\s*,\\s*"), ~ paste(head(.x, N_WORDS), collapse = ", "))) %>%
  left_join(label_places, by = "topic") %>%
  left_join(examples, by = "topic") %>%
  arrange(topic)

write_json(list(
  n_france = total_fr, n_us = total_us,
  points = list(x = round(theses$x, 3), y = round(theses$y, 3),
                topic = match(theses$topic_all, topics$topic) - 1L, # index in topics
                country = as.integer(theses$country == "United States")),
  topics = topics
), here(post_path, "interactive", "map_data.json"), auto_unbox = TRUE, digits = NA)

cli::cli_alert_success("-> interactive/map_data.json: {nrow(theses)} theses, {nrow(topics)} topics")

# Data of the interactive maps of the theses (interactive/map.js): one node per thesis, at
# its place on the maps of 6_map_2d.py, and for each topic what the tooltip shows.
#
# Reads:  website_data/americanization/corpus.parquet, doc_topic.parquet, topics.parquet,
#         map_2d.parquet, proximity.parquet; topic_labels.csv
# Writes: application/americanization/interactive/map_data.json
#   points, in a random order (the order in which they are drawn): country (0 France,
#     1 United States), american (% of American titles among the closest,
#     5_proximity.py), topic at each level (index in topics).
#   maps: for each repulsion, the coordinates x 200 as 16-bit integers written in base64.
#   topics, for each level: label, words, a few titles of each country, and centre: the
#     thesis at the centre of the topic, where its name is written (index in points).
#   The shares of each country are computed in map.js.
#         application/americanization/interactive/map_titles.json: title and year of each
#   thesis, in the same order as the points (tooltip of the first map, without topics)

source(here::here("paths_and_packages.R"))
pacman::p_load(tidyverse, arrow, jsonlite)

website_data_path <- here(data_path, "website_data", "americanization")
post_path <- here("application", "americanization")
n_titles <- 4 # titles of each country per topic
levels <- c("broad", "medium", "fine")

set.seed(1)
theses <- read_parquet(here(website_data_path, "corpus.parquet")) %>%
  select(thesis_id, country, year, title) %>%
  inner_join(read_parquet(here(website_data_path, "doc_topic.parquet")), by = "thesis_id") %>%
  inner_join(read_parquet(here(website_data_path, "proximity.parquet")) %>%
               filter(version == "translated") %>%
               transmute(thesis_id, american = if_else(country == "France", share_other, 1 - share_other)),
             by = "thesis_id") %>%
  slice_sample(prop = 1) %>% # random drawing order: no country hidden below the other
  mutate(index = row_number() - 1L)

# one row per thesis and repulsion
places <- read_parquet(here(website_data_path, "map_2d.parquet")) %>%
  inner_join(select(theses, thesis_id, index), by = "thesis_id") %>%
  arrange(index)

to_base64 <- function(x) base64_enc(writeBin(as.integer(round(200 * x)), raw(), size = 2, endian = "little"))
maps <- map(c(weak = "weak", medium = "medium", strong = "strong"), \(strength) {
  coordinates <- places %>% filter(repulsion == strength)
  stopifnot(nrow(coordinates) == nrow(theses), max(abs(c(coordinates$x, coordinates$y))) < 160)
  list(x = to_base64(coordinates$x), y = to_base64(coordinates$y))
})

labels <- read_csv(here(post_path, "topic_labels.csv"), show_col_types = FALSE) %>%
  left_join(read_parquet(here(website_data_path, "topics.parquet")), by = c("level", "topic"))

describe_topics <- function(the_level) {
  data <- theses %>% mutate(topic = .data[[the_level]])
  examples <- data %>%
    slice_sample(n = n_titles, by = c(topic, country)) %>%
    arrange(year) %>%
    summarise(titles = list(paste0(str_trunc(title, 120), " (", year, ")")), .by = c(topic, country)) %>%
    pivot_wider(names_from = country, values_from = titles) %>%
    rename(titles_fr = France, titles_us = `United States`)
  centres <- places %>%
    filter(repulsion == "medium") %>%
    inner_join(select(data, index, topic), by = "index") %>%
    mutate(distance = (x - median(x))^2 + (y - median(y))^2, .by = topic) %>%
    slice_min(distance, n = 1, with_ties = FALSE, by = topic) %>%
    select(topic, centre = index)
  topics <- labels %>%
    filter(level == the_level) %>%
    select(topic, label, words) %>%
    left_join(centres, by = "topic") %>%
    left_join(examples, by = "topic") %>%
    arrange(topic)
  if (!identical(as.integer(topics$topic), sort(unique(as.integer(data$topic))))) cli_abort("topic_labels.csv does not match doc_topic.parquet.")
  topics
}

write_json(list(
  points = list(country = as.integer(theses$country == "United States"),
                american = round(100 * theses$american),
                topic = map(set_names(levels), ~ theses[[.x]])), # numbered from 0, as in topics
  maps = maps,
  topics = map(set_names(levels), describe_topics)
), here(post_path, "interactive", "map_data.json"), auto_unbox = TRUE, digits = NA, na = "null", null = "null")

write_json(list(title = str_trunc(theses$title, 150), year = theses$year),
           here(post_path, "interactive", "map_titles.json"))

cli_alert_success("-> interactive/map_data.json: {nrow(theses)} theses")

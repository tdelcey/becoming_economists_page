# Corpus of the titles of French and American theses, one line per thesis
#
# Input : cleaned tables of FR and US (thesis_metadata, thesis_text, thesis_edge,
#         thesis_individual; us_list_entry for the US years)
# Output: website_data/bertopic_fr_us/corpus.parquet
#         (one line per thesis: country, year, language, title, gender of the author)
#         website_data/bertopic_fr_us/translations.parquet
#         (English titles of French theses written in French: language test)

source(here::here("paths_and_packages.R"))
library(arrow)

website_data_path <- here(data_path, "website_data", "bertopic_fr_us")
dir.create(website_data_path, showWarnings = FALSE, recursive = TRUE)

# Gender of the author of each thesis
author_gender <- function(country_path) {
  edges <- readRDS(here(country_path, "thesis_edge.rds")) %>%
    filter(entity_role == "author") %>%
    distinct(thesis_id, entity_id)
  individuals <- readRDS(here(country_path, "thesis_individual.rds")) %>%
    distinct(entity_id, gender_expanded)
  edges %>%
    left_join(individuals, by = "entity_id") %>%
    # one author per thesis; a thesis with two authors of different gender gets NA
    summarise(gender = if (n_distinct(gender_expanded) == 1) first(gender_expanded) else NA_character_,
              .by = thesis_id)
}

#### FRANCE ####

fr_metadata <- readRDS(here(FR_cleaned_tables_path, "thesis_metadata.rds")) %>%
  filter(preferred_record) %>%
  select(thesis_id, year = year_defence, thesis_language = language)

fr_titles <- readRDS(here(FR_cleaned_tables_path, "thesis_text.rds")) %>%
  filter(text_type == "title", !is.na(text), text != "") %>%
  distinct(thesis_id, language, .keep_all = TRUE) %>%
  select(thesis_id, title_language = language, title = text)

# The title in the language of the thesis; otherwise the French title,
# otherwise the English one (a few theses in other languages)
fr_corpus <- fr_metadata %>%
  mutate(thesis_language = if_else(thesis_language %in% c("fr", "en"), thesis_language, "other")) %>%
  left_join(fr_titles, by = "thesis_id", relationship = "one-to-many") %>%
  mutate(rank = case_when(
    title_language == thesis_language ~ 1,
    title_language == "fr" ~ 2,
    title_language == "en" ~ 3,
    TRUE ~ 4
  )) %>%
  slice_min(rank, n = 1, with_ties = FALSE, by = thesis_id) %>%
  filter(!is.na(title)) %>%
  select(-rank) %>%
  left_join(author_gender(FR_cleaned_tables_path), by = "thesis_id") %>%
  mutate(country = "France", year_source = "defence")

# English translations of the titles of theses written in French
fr_translations <- fr_corpus %>%
  filter(title_language == "fr") %>%
  select(thesis_id) %>%
  inner_join(filter(fr_titles, title_language == "en"), by = "thesis_id") %>%
  select(thesis_id, title_en = title)

#### UNITED STATES ####

# The preferred record of a group is the entry printed as conferred when there is
# one; a thesis printed only once, in preparation, is kept with the year of its list
us_lists <- readRDS(here(US_cleaned_tables_path, "us_list_entry.rds")) %>%
  select(thesis_id, list_year, thesis_status)

us_corpus <- readRDS(here(US_cleaned_tables_path, "thesis_metadata.rds")) %>%
  filter(preferred_record) %>%
  select(thesis_id, year_defence) %>%
  left_join(us_lists, by = "thesis_id") %>%
  mutate(
    year = coalesce(year_defence, list_year),
    year_source = if_else(is.na(year_defence), "list", "defence")
  ) %>%
  inner_join(
    readRDS(here(US_cleaned_tables_path, "thesis_text.rds")) %>%
      filter(text_type == "title", !is.na(text), text != "") %>%
      distinct(thesis_id, .keep_all = TRUE) %>%
      select(thesis_id, title_language = language, title = text),
    by = "thesis_id"
  ) %>%
  left_join(author_gender(US_cleaned_tables_path), by = "thesis_id") %>%
  mutate(country = "United States", thesis_language = "en") %>%
  select(thesis_id, year, thesis_language, title_language, title, gender, country,
         year_source, thesis_status)

#### SAVE ####

corpus <- bind_rows(fr_corpus, us_corpus) %>%
  filter(!is.na(year)) %>%
  mutate(title = str_squish(str_remove_all(title, '"')),
         gender = na_if(gender, "")) %>%
  select(thesis_id, country, year, year_source, thesis_status, thesis_language,
         title_language, title, gender)

cli_alert_info("{nrow(corpus)} titles: {sum(corpus$country == 'France')} French, {sum(corpus$country == 'United States')} American; {nrow(fr_translations)} English translations.")
stopifnot(!anyDuplicated(corpus$thesis_id))

write_parquet(corpus, here(website_data_path, "corpus.parquet"))
write_parquet(fr_translations, here(website_data_path, "translations.parquet"))

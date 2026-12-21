# Corpus of the titles of French and American theses, one line per thesis
#
# Choices:
# - one record per thesis (preferred_record);
# - universities of the United States only: the AEA lists also print Canadian theses;
# - American theses never printed as conferred: the year of their (last) list;
# - French theses: the French title whenever there is one, even for a thesis written in
#   English, so that the language of the title does not change over time. It is then
#   translated (2_translate_titles.py): all the titles are compared in English.
#
# Input : cleaned tables of FR and US (thesis_metadata, thesis_text; us_list_entry)
# Output: website_data/americanization/corpus.parquet (one line per thesis)
#         website_data/americanization/english_titles.parquet
#         (English titles given by the authors of French theses: test of the translation)

source(here::here("paths_and_packages.R"))
library(arrow)

website_data_path <- here(data_path, "website_data", "americanization")
dir.create(website_data_path, showWarnings = FALSE, recursive = TRUE)
period <- yaml::read_yaml(here("application", "americanization", "scripts", "period.yml"))

# France ----

fr_titles <- readRDS(here(FR_cleaned_tables_path, "thesis_text.rds")) %>%
  as_tibble() %>%
  filter(text_type == "title", language %in% c("fr", "en"), !is.na(text), text != "") %>%
  distinct(thesis_id, language, .keep_all = TRUE) %>%
  select(thesis_id, language, text) %>%
  pivot_wider(names_from = language, values_from = text, names_prefix = "title_")

fr_corpus <- readRDS(here(FR_cleaned_tables_path, "thesis_metadata.rds")) %>%
  as_tibble() %>%
  filter(preferred_record) %>%
  select(thesis_id, year = year_defence, thesis_language = language,
         university = institution_thesis_name) %>%
  inner_join(fr_titles, by = "thesis_id") %>%
  mutate(country = "France",
         year_source = "defence",
         title = coalesce(title_fr, title_en),
         title_language = if_else(is.na(title_fr), "en", "fr"))

# United States ----

us_lists <- readRDS(here(US_cleaned_tables_path, "us_list_entry.rds")) %>%
  as_tibble() %>%
  summarise(list_year = max(list_year), .by = thesis_id)

us_corpus <- readRDS(here(US_cleaned_tables_path, "thesis_metadata.rds")) %>%
  as_tibble() %>%
  filter(preferred_record, country == "United States", !is.na(title), title != "") %>%
  left_join(us_lists, by = "thesis_id") %>%
  mutate(year = coalesce(year_defence, list_year),
         year_source = if_else(is.na(year_defence), "list", "defence"),
         title_language = "en") %>%
  select(thesis_id, country, year, year_source, thesis_language = language,
         university = institution_thesis_name, title, title_language)

# Both countries ----

corpus <- bind_rows(fr_corpus, us_corpus) %>%
  filter(between(year, period$year_min, period$year_max)) %>%
  mutate(title = str_squish(str_remove_all(title, '"'))) %>%
  select(thesis_id, country, year, year_source, thesis_language, university, title, title_language)

if (anyDuplicated(corpus$thesis_id)) cli_abort("Duplicated thesis_id in the corpus.")
if (any(is.na(corpus$title) | corpus$title == "")) cli_abort("Empty titles in the corpus.")

english_titles <- fr_corpus %>%
  filter(thesis_id %in% corpus$thesis_id, title_language == "fr", !is.na(title_en)) %>%
  select(thesis_id, title_en)

write_parquet(corpus, here(website_data_path, "corpus.parquet"))
write_parquet(english_titles, here(website_data_path, "english_titles.parquet"))

cli_alert_success("{nrow(corpus)} theses: {sum(corpus$country == 'France')} French, {sum(corpus$country == 'United States')} American.")

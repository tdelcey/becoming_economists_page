# Titles without their format
#
# "Three essays on", "Essays in" and their French equivalents say the format of the thesis
# and not its subject. They are removed from the text given to the topic model
# (topic_title) and counted apart (essays, found on the original titles).
#
# Input : website_data/americanization/corpus.parquet, titles_en.parquet, english_titles.parquet
# Output: website_data/americanization/essays.parquet (thesis_id, essays)
#         website_data/americanization/topic_titles.parquet, one line per thesis and version:
#         - translated: the title in English, translated if it is French (the main one);
#         - author: the English title given by the author of a French thesis;
#         - original: French theses, the title in the language of the thesis.

source(here::here("paths_and_packages.R"))
library(arrow)
website_data_path <- here(data_path, "website_data", "americanization")

corpus <- read_parquet(here(website_data_path, "corpus.parquet"))
titles_en <- read_parquet(here(website_data_path, "titles_en.parquet"))
english_titles <- read_parquet(here(website_data_path, "english_titles.parquet"))

# Essays ----
# in the plural: "Essai sur", in the singular, is an old form of French title
numbers <- "(two|three|four|five|six|deux|trois|quatre|cinq|six)"
essays_pattern <- regex(glue("\\b(essays|essais)\\b|\\b{numbers} (\\w+ )?(papers|articles)\\b"), ignore_case = TRUE)

essays <- corpus %>%
  mutate(essays = str_detect(title, essays_pattern)) %>%
  select(thesis_id, essays)

# Versions of the titles ----
fr_theses <- filter(corpus, country == "France") %>%
  left_join(english_titles, by = "thesis_id")

versions <- bind_rows(
  translated = titles_en %>% select(thesis_id, title = title_en),
  author = english_titles %>% select(thesis_id, title = title_en),
  original = fr_theses %>%
    mutate(title = if_else(thesis_language %in% "en", coalesce(title_en, title), title)) %>%
    select(thesis_id, title),
  .id = "version"
)

# Remove the format ----
prefix <- regex(paste0(
  "^\\W*(\\w+\\s+){0,3}?(essays?|essais?|", numbers, "\\s+(\\w+\\s+)?(papers|articles))\\s*:?\\s+",
  "(in the|on the|in|on|about|of|at|to|regarding|concerning|sur la|sur les|sur le|sur|en|de|d')\\s+"
), ignore_case = TRUE)
suffix <- regex(paste0("\\s*[:;,.(-]+\\s*(\\w+\\s+){0,2}(essays|essais)\\W*$"), ignore_case = TRUE)
# the translation writes "Test on" or "Tests on" for "Essai sur" and "Essais sur"
translated_essay <- regex("^(tests?|trials?|attempts?) (on the|on|of|at|to)\\s+", ignore_case = TRUE)
french_essay <- corpus %>% filter(str_detect(title, regex("^essais?\\b", ignore_case = TRUE))) %>% pull(thesis_id)

topic_titles <- versions %>%
  mutate(stripped = title %>% str_remove(prefix) %>% str_remove(suffix),
         stripped = if_else(version == "translated" & thesis_id %in% french_essay,
                            str_remove(stripped, translated_essay), stripped),
         stripped = str_squish(stripped),
         topic_title = if_else(nchar(stripped) >= 4, stripped, title)) %>%
  select(version, thesis_id, title, topic_title)

if (sum(topic_titles$version == "translated") != nrow(corpus)) cli_abort("Theses without an English title.")

write_parquet(essays, here(website_data_path, "essays.parquet"))
write_parquet(topic_titles, here(website_data_path, "topic_titles.parquet"))
cli_alert_success("{sum(essays$essays)} titles in essays; format removed from {sum(topic_titles$title != topic_titles$topic_title)} titles.")

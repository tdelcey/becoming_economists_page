# Titles given to the topic model: in English, without the format of the thesis
#
# "Three essays on", "Essays in"... say how the thesis is made, not what it is about. They are
# also more frequent in economics than elsewhere: left in the titles, they would help to separate
# economics from its neighbours for a reason that is not the subject. Same rule as in the post on
# Americanization (application/americanization/scripts/3_topic_titles.R).
#
# 906 titles have no English version from their author: they were translated by Claude (Opus 5.5) in
# December 2026. The translations are in translated_titles.csv, next to the original titles, and can
# be corrected there by hand; run this script and the next ones again afterwards.
#
# Input : corpus.parquet, translated_titles.csv (thesis_id, title_original, title_language, title_en)
# Output: topic_titles.parquet (thesis_id, title_en, translated, topic_title)

source(here::here("paths_and_packages.R"))
library(arrow)
website_data_path <- here(data_path, "website_data", "belgium_frontier")

translated <- read_csv(here("application", "belgium_frontier", "scripts", "translated_titles.csv"), show_col_types = FALSE) %>%
  select(thesis_id, by_claude = title_en)
numbers <- "(two|three|four|five|six)"
prefix <- regex(paste0(
  "^\\W*(\\w+\\s+){0,3}?(essays?|", numbers, "\\s+(\\w+\\s+)?(papers|articles))\\s*:?\\s+",
  "(in the|on the|in|on|about|of|at|to|regarding|concerning)\\s+"), ignore_case = TRUE)
suffix <- regex("\\s*[:;,.(-]+\\s*(\\w+\\s+){0,2}essays\\W*$", ignore_case = TRUE)
# KU Leuven often adds the Dutch title between brackets after the English one
dutch_brackets <- "\\s*\\([^()]*\\b(van|het|een|voor|de|en|in|op)\\b[^()]*\\)\\s*$"

topic_titles <- read_parquet(here(website_data_path, "corpus.parquet")) %>%
  left_join(translated, by = "thesis_id") %>%
  mutate(
    translated = is.na(title_en),
    title_en = str_squish(str_remove_all(coalesce(title_en, by_claude), '"')),
    without_dutch = if_else(source == "lirias", str_remove(title_en, dutch_brackets), title_en),
    stripped = without_dutch %>% str_remove(prefix) %>% str_remove(suffix) %>% str_squish(),
    topic_title = if_else(nchar(stripped) >= 4, stripped, title_en)
  ) %>%
  select(thesis_id, title_en, translated, topic_title)

if (any(is.na(topic_titles$topic_title) | topic_titles$topic_title == "")) cli_abort("Theses without an English title.")
write_parquet(topic_titles, here(website_data_path, "topic_titles.parquet"))
cli_alert_success("{sum(topic_titles$translated)} titles translated; format or Dutch title removed from {sum(topic_titles$topic_title != topic_titles$title_en)}.")

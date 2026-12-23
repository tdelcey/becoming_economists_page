# Corpus of the post on the frontier of economics: the Belgian theses and the criteria of selection
#
# Goal: one line per thesis of the published net, with what is needed to try several definitions of
#   economics, and one line per record of every discipline (score only) for the figure on what lies
#   outside the net.
#
# Choices:
# - one record per thesis (preferred_record);
# - titles only for the topics: ULB and Antwerp give no abstract, so that abstracts would make the
#   text of a thesis depend on its university;
# - title in English: the one given by the author when there is one, otherwise the main title, to
#   be translated (translated_titles.csv, see 2_topic_titles.R);
# - the format of the thesis ("Three essays on...") is removed from the title given to the topic
#   model, as in the post on Americanization, and kept in the variable `essays`;
# - three groups of faculties, from `rule_unit`; KU Leuven gives none.
#
# Input : cleaned tables of BE (thesis_metadata, thesis_selection, thesis_text, thesis_edge,
#         thesis_individual); economics_all_records.rds (every discipline, not published)
# Output: website_data/belgium_frontier/corpus.parquet, titles_to_translate.parquet,
#         all_records.parquet

source(here::here("paths_and_packages.R"))
library(arrow)

website_data_path <- here(data_path, "website_data", "belgium_frontier")
dir.create(website_data_path, showWarnings = FALSE, recursive = TRUE)
read_be <- \(name) as_tibble(readRDS(here(BE_intermediate_data_path, "cleaned_tables", paste0(name, ".rds"))))

metadata <- read_be("thesis_metadata") %>% filter(preferred_record)
selection <- read_be("thesis_selection")

# Universities ----
# short names; the universities split around 1970 go with their successors in the same city and language
universities <- tribble(
  ~pattern,                                                   ~university,
  "catholique de Louvain|catholiques de Mons|Saint-Louis",     "UCLouvain",
  "Katholieke Universiteit Leuven",                            "KU Leuven",
  "Gent|Gand",                                                "UGent",
  "Université libre de Bruxelles",                            "ULB",
  "Vrije Universiteit",                                       "VUB",
  "Antwerp|Anvers|Ignatius|Rijksuniversitair Centrum",        "UAntwerpen",
  "Liège|Gembloux",                                           "ULiège",
  "Namur",                                                    "UNamur",
  "Mons",                                                     "UMONS"
)
short_university <- function(x) {
  universities$university[map_int(x, \(u) {
    found <- which(str_detect(coalesce(u, ""), regex(universities$pattern, ignore_case = TRUE)))
    if (length(found) == 0) NA_integer_ else found[1]
  })]
}

# Gender of the author, from the first name when no reference file gives it (gender_expanded) ----
authors <- read_be("thesis_edge") %>%
  filter(entity_role == "author") %>%
  distinct(thesis_id, .keep_all = TRUE) %>%
  left_join(read_be("thesis_individual") %>% select(entity_id, gender = gender_expanded), by = "entity_id") %>%
  select(thesis_id, gender)

# Titles in English given by the authors ----
english_titles <- read_be("thesis_text") %>%
  filter(text_type == "title", language == "en", !is.na(text), text != "") %>%
  distinct(thesis_id, .keep_all = TRUE) %>%
  select(thesis_id, title_en = text)

essays_pattern <- regex("\\b(essays|essais)\\b|\\b(two|three|four|five|six|deux|trois|quatre|cinq|six) (\\w+ )?(papers|articles)\\b", ignore_case = TRUE)

corpus <- metadata %>%
  inner_join(selection, by = "thesis_id") %>%
  left_join(english_titles, by = "thesis_id") %>%
  left_join(authors, by = "thesis_id") %>%
  mutate(
    title = str_squish(str_remove_all(title, '"')),
    university = short_university(institution_thesis_name),
    essays = str_detect(title, essays_pattern),
    faculty = recode_values(rule_unit,
      c("economics", "economics_management") ~ "Economics (alone or with management)",
      "mixed_faculty" ~ "Economics with social sciences",
      c("management", "near", "other") ~ "Another field",
      default = "Unknown")
  ) %>%
  select(thesis_id, year = year_defence, university, institution = institution_thesis_name, source, title, title_language, language,
         title_en, gender, essays, score = economics_score, rule_unit, faculty, rule_dictionary, rule_supervisor,
         n_rules_known, n_rules_failed, rule_label, url)

if (anyDuplicated(corpus$thesis_id)) cli_abort("Duplicated thesis_id in the corpus.")
if (any(is.na(corpus$title) | corpus$title == "")) cli_abort("Empty titles in the corpus.")

to_translate <- corpus %>%
  filter(is.na(title_en)) %>%
  select(thesis_id, title, title_language)

all_records <- readRDS(here(BE_intermediate_data_path, "economics_all_records.rds")) %>%
  as_tibble() %>%
  select(thesis_id, source, score = economics_score, rule_unit, rule_label)

write_parquet(corpus, here(website_data_path, "corpus.parquet"))
write_parquet(to_translate, here(website_data_path, "titles_to_translate.parquet"))
write_parquet(all_records, here(website_data_path, "all_records.parquet"))
cli_alert_success("{nrow(corpus)} theses, {nrow(to_translate)} titles to translate; {nrow(all_records)} records of every discipline.")

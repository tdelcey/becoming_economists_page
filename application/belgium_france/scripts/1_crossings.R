#################### Belgium and France: persons in both databases ####################

#' Purpose: the persons who appear in the French and in the Belgian databases, and what they did in each country.
#' Input  : the final tables of the two databases (intermediate_data/<COUNTRY>/cleaned_tables/), linked by `entity_id`.
#' Output : in website_data/belgium_france/
#'   - persons.parquet    : one row per person in both databases, joint doctorates left out (roles in each country)
#'   - crossings.parquet  : one row per person who defended in one country and supervised in the other
#'   - supervisors.parquet: one row per Belgian university and supervisor (is this person in the French database?)
#'   - joint.parquet      : the joint doctorates
#'   - figures.rds        : the numbers quoted in the text
#' Main choices:
#'   - One record per thesis (`preferred_record`).
#'   - A joint doctorate puts its author, supervisors and jury in both databases although nobody moved. It is left out
#'     when its two records are found (same author and close title, defences at most two years apart), or when one
#'     database names a university of the other country as partner. Unrecorded joint doctorates remain.

source(here::here("paths_and_packages.R"))
source(here("application", "belgium_france", "functions.R"))
pacman::p_load(stringdist)
dir.create(website_data_path, showWarnings = FALSE)

read_table <- \(country, table) readRDS(here(intermediate_data_path, country, "cleaned_tables", paste0(table, ".rds"))) %>% as_tibble()
countries <- c(France = "FR", Belgium = "BE")
theses <- map(countries, \(x) read_table(x, "thesis_metadata") %>% filter(preferred_record) %>% mutate(year = as.integer(year_defence)))
edges <- map(countries, \(x) read_table(x, "thesis_edge"))
individuals <- map(countries, \(x) read_table(x, "thesis_individual"))
institutions <- map(countries, \(x) read_table(x, "thesis_institution"))

# Joint doctorates ----
simplify_text <- \(x) x %>% stri_trans_general("Latin-ASCII") %>% str_to_lower() %>% str_replace_all("[^a-z0-9]+", " ") %>% str_squish()
# Words of the author's name longer than three letters: one in common is enough, with a close title
# (surnames are written in different ways: "Lazzaro" and "Lazarro", "Valdez Quintero")
authors <- map(theses, \(x) transmute(x, thesis_id, year, author, author_id, title = simplify_text(title)))
name_words <- map(authors, \(x) x %>% mutate(word = str_split(simplify_text(author), " ")) %>% unnest(word) %>% filter(nchar(word) > 3))
pairs <- inner_join(name_words$Belgium, name_words$France, by = "word", suffix = c("_be", "_fr"), relationship = "many-to-many") %>%
  distinct(pick(-word)) %>%
  filter(abs(year_be - year_fr) <= 2) %>%
  mutate(distance = stringdist(title_be, title_fr, method = "lv") / pmax(nchar(title_be), nchar(title_fr))) %>%
  filter(distance < 0.3 | author_id_be == author_id_fr)

# Partner universities of the other country. Three French partners of Belgian theses have no country in the table: added by name
# (none of the partners without country in the French table is Belgian, checked on 2026-12-24).
no_country <- c("AgroParisTech", "Paris 1 Panthéon-Sorbonne", "Cachan, Val-de-Marne")
partner <- function(country, other) {
  ids <- institutions[[country]] %>% filter(country_name == other | (is.na(country_name) & other == "France" & str_detect(entity_name, paste(no_country, collapse = "|")))) %>% pull(entity_id)
  edges[[country]] %>% filter(entity_role == "institution_cotutelle", entity_id %in% ids, thesis_id %in% theses[[country]]$thesis_id) %>% pull(thesis_id) %>% unique()
}
# A thesis whose Belgian record is matched is counted once
partner_only <- list(France = setdiff(partner("France", "Belgium"), pairs$thesis_id_fr), Belgium = setdiff(partner("Belgium", "France"), pairs$thesis_id_be))
joint_ids <- unique(c(pairs$thesis_id_fr, pairs$thesis_id_be, partner_only$France, partner_only$Belgium))
write_parquet(pairs, here(website_data_path, "joint.parquet"))

# Persons in both databases ----
role_names <- c(author = "author", coauthor = "author", supervisor = "supervisor", president = "jury", reviewer = "jury", member = "jury")
mentions <- map(names(countries), \(x) edges[[x]] %>%
  filter(entity_role %in% names(role_names)) %>%
  inner_join(select(theses[[x]], thesis_id, year, university = university_name, institution = institution_thesis_name, title), by = "thesis_id") %>%
  mutate(role = unname(role_names[entity_role]), country = x) %>%
  distinct(thesis_id, entity_id, role, year, university, institution, title, country)) %>% bind_rows()
all_shared <- intersect(individuals$France$entity_id, individuals$Belgium$entity_id)
apart <- mentions %>% filter(!thesis_id %in% joint_ids)
shared <- apart %>% filter(entity_id %in% all_shared) %>% filter(n_distinct(country) == 2, .by = entity_id)
person_names <- individuals$Belgium %>% transmute(entity_id, name = paste(entity_firstname, entity_name))

persons <- shared %>% distinct(entity_id, country, role) %>%
  summarise(roles = paste(sort(role), collapse = "+"), .by = c(entity_id, country)) %>%
  pivot_wider(names_from = country, values_from = roles) %>% left_join(person_names, by = "entity_id")
write_parquet(persons, here(website_data_path, "persons.parquet"))

# Thesis in one country, supervision in the other ----
own_thesis <- shared %>% filter(role == "author") %>% arrange(desc(year)) %>% distinct(entity_id, .keep_all = TRUE) %>% # last thesis, if several
  select(entity_id, from = country, thesis_year = year, thesis_university = university)
crossings <- shared %>% filter(role == "supervisor") %>% inner_join(own_thesis, by = "entity_id") %>% filter(country != from) %>%
  mutate(short = short_university(university)) %>%
  summarise(n = n_distinct(thesis_id), first = min(year), last = max(year),
            supervised_at = paste(unique(short[order(-ave(seq_along(short), short, FUN = length))]), collapse = ", "),
            main = names(sort(table(short), decreasing = TRUE))[1], full = paste(unique(university), collapse = " | "),
            .by = c(entity_id, from, thesis_year, thesis_university)) %>%
  mutate(trained_at = short_university(thesis_university)) %>% left_join(person_names, by = "entity_id")
write_parquet(crossings, here(website_data_path, "crossings.parquet"))

# Supervisors of the Belgian universities ----
scores <- read_table("BE", "thesis_selection")
supervisors <- apart %>% filter(country == "Belgium", role == "supervisor") %>%
  mutate(short = short_university(university)) %>%
  left_join(select(individuals$Belgium, entity_id, first = entity_firstname), by = "entity_id") %>%
  mutate(in_france = entity_id %in% shared$entity_id, initials_only = is.na(first) | str_detect(first, "^([A-Z]{1,2}[. -]*)+$"))
write_parquet(supervisors, here(website_data_path, "supervisors.parquet"))

# Numbers quoted in the text ----
known <- apart %>% filter(role == "supervisor") %>% distinct(entity_id, country) %>%
  left_join(apart %>% filter(role == "author") %>% distinct(entity_id, thesis_country = country), by = "entity_id", relationship = "many-to-many")
figures <- list(
  shared = length(all_shared), pairs = n_distinct(pairs$thesis_id_be), partner_only = lengths(partner_only), persons = nrow(persons),
  jury_only = sum(persons$France == "jury" & persons$Belgium == "jury"),
  supervisors = count(distinct(filter(apart, role == "supervisor"), entity_id, country), country) %>% deframe(),
  known = count(known, country, thesis_country), theses = map_int(theses, nrow),
  # share of theses with at least one member of the jury recorded
  juries_be = mentions %>% filter(country == "Belgium") %>% summarise(jury = any(role == "jury"), .by = c(thesis_id, university)) %>% summarise(n = n(), jury = mean(jury), .by = university),
  juries_fr = mentions %>% filter(country == "France", year >= 1990) %>% summarise(jury = any(role == "jury"), .by = c(thesis_id, year)) %>% summarise(jury = mean(jury), .by = year) %>% arrange(year)
)
saveRDS(figures, here(website_data_path, "figures.rds"))
str(figures, max.level = 1); print(figures$known); print(count(crossings, from))

# Checks: does the difference between universities come from the data? ----
# (a) supervisors written with initials only, who cannot be linked by name; (b) theses close to the core of economics only
print(names(scores))
score_column <- str_subset(names(scores), "score")[1]
checks <- supervisors %>% left_join(select(scores, thesis_id, score = all_of(score_column)), by = "thesis_id") %>%
  summarise(core = any(score >= 0.9, na.rm = TRUE), recent = any(year >= 2010, na.rm = TRUE), n_theses = n_distinct(thesis_id), .by = c(short, entity_id, in_france, initials_only)) %>%
  summarise(supervisors = n(), linked = sum(in_france), share = mean(in_france), initials = mean(initials_only), share_full_names = mean(in_france[!initials_only]),
            n_core = sum(core), share_core = mean(in_france[core]), share_recent = mean(in_france[recent]), share_3plus = mean(in_france[n_theses >= 3]), n_3plus = sum(n_theses >= 3), .by = short) %>% arrange(desc(share))
print(checks, width = 200, n = 20)
write_parquet(checks, here(website_data_path, "checks.parquet"))

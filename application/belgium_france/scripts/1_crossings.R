#################### Belgium and France: persons in both databases ####################

#' Purpose: the persons who appear in the French and in the Belgian databases, and what they did in each country.
#' Input  : the final tables of the two databases (intermediate_data/<COUNTRY>/cleaned_tables/), linked by `entity_id`.
#' Output : in website_data/belgium_france/
#'   - persons.parquet    : one row per person in both databases, joint doctorates left out (roles in each country)
#'   - crossings.parquet  : one row per person who defended in one country and supervised in the other
#'   - supervisors.parquet: one row per Belgian university and supervisor (is this person in the French database?)
#'   - joint.parquet      : the joint doctorates
#'   - visits.parquet     : the seats on juries of the other country
#'   - visits_to_france.parquet: those of persons based in Belgium, with what is new or repeated
#'   - known_juries.parquet: French theses since 2010 with a known jury (member based in Belgium? topic, language, city)
#'   - links.rds          : returns to the same city or colleague, against chance; persons trained across the border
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

# Visits: from which country, how often, on which subjects? ----
# A "visit" is a seat on the jury of a thesis of the country where the person is not based.
# Base of a person: the country where they supervised the most theses; without supervision (or as many in both), the
# country of the universities named in their IdRef note, if they are all in one country. Otherwise unknown: left out.
belgian_places <- "Li[eè]ge|Louvain|Leuven|Namur|Bruxelles|Brussel|Gand|Gent|Ghent|Anvers|Antwerp|Mons|Belg|Saint-Louis"
french_places <- paste0("Paris|Toulouse|Marseille|Lille|Lyon|Strasbourg|Nancy|Lorraine|Bordeaux|Nantes|Rennes|Grenoble|Nice|Montpellier|Orléans|Dijon|",
  "Bourgogne|Clermont|Cergy|Evry|INRA|CNRS|EHESS|Dauphine|Reims|Caen|Rouen|Angers|Franche-Comt|Nanterre|HEC|ESSEC|IRD|CIRAD|France|Picardie|Artois|",
  "Valenciennes|Poitiers|Tours|Metz|Savoie|Corse|Pau")
notes <- bind_rows(individuals) %>% distinct(entity_id, .keep_all = TRUE) %>% transmute(entity_id, note = replace_na(information, ""))
base <- shared %>%
  summarise(in_belgium = n_distinct(thesis_id[country == "Belgium" & role == "supervisor"]),
            in_france = n_distinct(thesis_id[country == "France" & role == "supervisor"]), .by = entity_id) %>%
  left_join(notes, by = "entity_id") %>%
  mutate(note_be = str_detect(note, belgian_places), note_fr = str_detect(note, french_places),
         base = case_when(in_belgium > in_france ~ "Belgium", in_france > in_belgium ~ "France",
                          note_be & !note_fr ~ "Belgium", note_fr & !note_be ~ "France")) %>%
  filter(!is.na(base)) %>% select(entity_id, base) %>%
  # Persons who supervised in Belgium but work elsewhere, found by reading the list of the visitors (evidence in the file)
  filter(!entity_id %in% read_csv(here(post_path, "not_based_in_belgium.csv"), show_col_types = FALSE)$entity_id)
cities <- read_csv(here(data_path, "website_data", "geography", "institution_city.csv"), show_col_types = FALSE) %>% distinct(university, .keep_all = TRUE) %>% select(university, city)
language <- select(theses$France, thesis_id, language)
last_thesis <- apart %>% filter(role == "author") %>% arrange(desc(year)) %>% distinct(entity_id, .keep_all = TRUE) %>% select(entity_id, trained_in = country, trained_at = university)
hosts <- apart %>% filter(role == "supervisor") %>% select(thesis_id, host = entity_id)
visits <- shared %>% filter(role == "jury") %>% inner_join(base, by = "entity_id") %>% filter(country != base) %>%
  distinct(thesis_id, entity_id, .keep_all = TRUE) %>% left_join(person_names, by = "entity_id") %>% left_join(cities, by = "university") %>%
  left_join(last_thesis, by = "entity_id") %>% left_join(language, by = "thesis_id")
# University of a person based in Belgium: where they supervised most, else where they sat on most juries
home <- shared %>% filter(country == "Belgium", role != "author") %>% mutate(home = short_university(university), weight = if_else(role == "supervisor", 100, 1)) %>%
  count(entity_id, home, wt = weight, sort = TRUE) %>% distinct(entity_id, .keep_all = TRUE) %>% select(-n)
visits <- left_join(visits, home, by = "entity_id")
write_parquet(visits, here(website_data_path, "visits.parquet"))
to_fr <- filter(visits, base == "Belgium") %>% arrange(year, thesis_id)

# Do they come back to the same place, to the same colleagues? Compared with the same visits whose city (or host) is drawn at random
again <- \(d) d %>% mutate(rank = row_number(), known = duplicated(city), .by = entity_id) %>% filter(rank > 1) %>% pull(known) %>% mean()
known_host <- \(d) d %>% mutate(known = duplicated(host), .by = entity_id) %>% summarise(known = any(known), .by = c(entity_id, thesis_id)) %>%
  mutate(rank = row_number(), .by = entity_id) %>% filter(rank > 1) %>% pull(known) %>% mean()
met <- to_fr %>% inner_join(hosts, by = "thesis_id", relationship = "many-to-many") %>% filter(host != entity_id)
# Each visit: in a new city, in a city already visited, or with a supervisor already met in a jury
met_before <- met %>% mutate(known = duplicated(host), .by = entity_id) %>% summarise(met_before = any(known), .by = c(entity_id, thesis_id))
to_fr %>% mutate(city_before = duplicated(city), .by = entity_id) %>% left_join(met_before, by = c("entity_id", "thesis_id")) %>%
  mutate(kind = case_when(met_before ~ "With a supervisor met before", city_before ~ "In a city visited before", .default = "In a new city")) %>%
  write_parquet(here(website_data_path, "visits_to_france.parquet"))
set.seed(1)
returns <- list(city = again(to_fr), city_random = replicate(300, again(mutate(to_fr, city = sample(city)))) %>% mean(),
                host = known_host(met), host_random = replicate(150, known_host(mutate(met, host = sample(host)))) %>% mean(),
                persons = n_distinct(to_fr$entity_id), visits = nrow(to_fr), several = to_fr %>% count(entity_id) %>% pull(n) %>% {mean(. > 1)},
                visits_of_several = to_fr %>% add_count(entity_id) %>% pull(n) %>% {mean(. > 1)})

# French theses since 2010 whose jury is known: is there a member based in Belgium?
known_juries <- apart %>% filter(country == "France", year >= 2010) %>% filter(any(role == "jury"), .by = thesis_id) %>% distinct(thesis_id, year, university, title) %>%
  mutate(visited = thesis_id %in% to_fr$thesis_id) %>% left_join(language, by = "thesis_id") %>% left_join(cities, by = "university") %>%
  left_join(hosts %>% left_join(last_thesis, by = c("host" = "entity_id")) %>% summarise(host_trained = case_when(any(trained_in %in% "Belgium") ~ "Belgium", any(trained_in %in% "France") ~ "France"), .by = thesis_id), by = "thesis_id")
# Topics of the article on Americanization (medium level), known for the French theses
american <- here(data_path, "website_data", "americanization")
known_juries <- known_juries %>% left_join(select(read_parquet(here(american, "doc_topic.parquet")), thesis_id, topic = medium), by = "thesis_id")
write_parquet(known_juries, here(website_data_path, "known_juries.parquet"))

# Supervisors of Belgium since 2000: who sits on French juries, those trained in France or in Belgium?
elsewhere <- setdiff(shared$entity_id, base$entity_id[base$base == "Belgium"])
bridges <- apart %>% filter(country == "Belgium", role == "supervisor", year >= 2000, !entity_id %in% elsewhere) %>% distinct(entity_id) %>%
  left_join(last_thesis, by = "entity_id") %>% mutate(visitor = entity_id %in% to_fr$entity_id) %>% summarise(n = n(), visitors = sum(visitor), .by = trained_in)
# Back to the university of the thesis
home_visits <- to_fr %>% filter(trained_in == "France") %>% mutate(back = if_else(short_university(university) == "Other universities", university == trained_at, short_university(university) == short_university(trained_at)))
saveRDS(list(returns = returns, bridges = bridges, back = c(visits = nrow(home_visits), back = sum(home_visits$back), persons = n_distinct(home_visits$entity_id), persons_back = n_distinct(home_visits$entity_id[home_visits$back]))),
        here(website_data_path, "links.rds"))
str(returns); print(bridges); print(tail(readRDS(here(website_data_path, "links.rds")), 1))
print(count(base, base)); print(known_juries %>% summarise(n = n(), k = sum(visited), s = mean(visited), .by = host_trained))
print(known_juries %>% summarise(n = n(), k = sum(visited), s = mean(visited), .by = city) %>% filter(n >= 40) %>% arrange(desc(s)), n = 20)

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

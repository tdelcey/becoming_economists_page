# Genealogy of the thesis supervisors (French database).
#
# A node is a person who supervised at least one thesis of the database; a link goes from a
# supervisor to a former student who became a supervisor too. A supervisor without any such link
# is a family of one person, with their students.
#
# Outputs:
#   - nodes.parquet, links.parquet  in website_data/genealogy
#   - students.parquet              all the students of these supervisors, whether or not they supervised
#   - genealogy.json, students.json   the same tables, read by genealogy.js
#
# Choices:
#   - one record per thesis: the records of a thesis (duplicate_group) are pooled;
#   - main link: a tree needs one parent per person. A person with several supervisors (several
#     theses, or a co-supervision) is placed under the supervisor of the last thesis defended
#     before supervising; among co-supervisors, the one who supervised the most theses. The
#     other links are kept (main = FALSE);
#   - gender: IdRef, completed with a guess from the first name, using INSEE data (gender_expanded);
#   - position in time: the year of the person's own thesis. If it is unknown (dated = FALSE), 29
#     years after their birth, or 12 years before the first thesis supervised if the birth is
#     unknown too; at the latest the year before this first thesis. On the people whose thesis
#     is dated, this is 4 years wrong on average.
#   - size of a family: the number of theses supervised by its members.

source(here::here("paths_and_packages.R"))
p_load(arrow, igraph, jsonlite)

genealogy_path <- here(data_path, "website_data", "genealogy")
dir.create(genealogy_path, showWarnings = FALSE)

# Data ----

metadata <- readRDS(here(FR_cleaned_tables_path, "thesis_metadata.rds")) |>
  as_tibble() |>
  mutate(thesis = coalesce(duplicate_group, thesis_id))
edges <- readRDS(here(FR_cleaned_tables_path, "thesis_edge.rds")) |> as_tibble()
individuals <- readRDS(here(FR_cleaned_tables_path, "thesis_individual.rds")) |> as_tibble()

# One row per thesis: the preferred record, and the year of another record if it has none
theses <- metadata |>
  arrange(desc(preferred_record)) |>
  summarise(year = dplyr::first(na.omit(year_defence)),
            title = dplyr::first(title),
            university = dplyr::first(coalesce(university_name, institution_thesis_name)),
            .by = thesis)

persons_theses <- edges |>
  inner_join(select(metadata, thesis_id, thesis), by = "thesis_id") |>
  distinct(thesis, entity_id, entity_role) |>
  left_join(theses, by = "thesis")

# Supervisors and links ----

supervisors <- persons_theses |>
  filter(entity_role == "supervisor") |>
  summarise(n_supervised = n_distinct(thesis),
            first_supervised = min(year, na.rm = TRUE),
            last_supervised = max(year, na.rm = TRUE),
            .by = entity_id)
if (any(!is.finite(supervisors$first_supervised))) {
  cli_abort("Supervisors without any dated thesis: see {.code supervisors}.")
}

own_theses <- persons_theses |>
  filter(entity_role %in% c("author", "coauthor"), entity_id %in% supervisors$entity_id) |>
  distinct(entity_id, thesis, year, title, university) |>
  left_join(supervisors, by = "entity_id")

links <- persons_theses |>
  filter(entity_role == "supervisor") |>
  select(thesis, from = entity_id) |>
  inner_join(select(own_theses, thesis, to = entity_id, year, first_supervised),
             by = "thesis", relationship = "many-to-many") |>
  filter(from != to) |>
  left_join(select(supervisors, from = entity_id, n_supervised), by = "from") |>
  mutate(before = coalesce(year < first_supervised, FALSE)) |>
  arrange(to, desc(before), desc(year), desc(n_supervised), thesis, from) |>
  distinct(from, to, .keep_all = TRUE) |>
  mutate(main = row_number() == 1, .by = to) |>
  select(from, to, thesis, year, main)

if (!is_dag(graph_from_data_frame(links))) {
  cli_abort("Someone is their own ancestor: see {.code feedback_arc_set(graph_from_data_frame(links))}.")
}

# Nodes ----

# The person's own thesis: the one of the main link, otherwise the last one before supervising
own_thesis <- own_theses |>
  left_join(links |> filter(main) |> transmute(entity_id = to, thesis, of_main_link = TRUE),
            by = c("entity_id", "thesis")) |>
  mutate(before = coalesce(year < first_supervised, FALSE)) |>
  arrange(entity_id, of_main_link, desc(before), desc(year), thesis) |>
  distinct(entity_id, .keep_all = TRUE) |>
  select(entity_id, thesis_year = year, thesis_title = title, thesis_university = university)

nodes <- supervisors |>
  left_join(own_thesis, by = "entity_id") |>
  left_join(select(individuals, entity_id, entity_name, entity_firstname, gender, gender_expanded, birth),
            by = "entity_id") |>
  mutate(name = str_squish(paste(coalesce(entity_firstname, ""), entity_name)),
         gender_source = case_when(!is.na(gender) ~ "IdRef",
                                   !is.na(gender_expanded) ~ "first name"),
         gender = coalesce(gender_expanded, "unknown"),
         birth_year = as.integer(str_extract(birth, "^\\d{4}$")),
         dated = !is.na(thesis_year),
         position = if_else(dated, thesis_year,
                            pmin(coalesce(birth_year + 29L, first_supervised - 12L), first_supervised - 1L)))

# Theses supervised in each family, named after its founder (no main link to a supervisor)
main_graph <- graph_from_data_frame(filter(links, main), vertices = select(nodes, entity_id))
families <- tibble(entity_id = V(main_graph)$name, family = components(main_graph)$membership)
family_theses <- persons_theses |>
  filter(entity_role == "supervisor") |>
  left_join(families, by = "entity_id") |>
  summarise(family_theses = n_distinct(thesis), .by = family)

nodes <- nodes |>
  left_join(families, by = "entity_id") |>
  left_join(family_theses, by = "family") |>
  select(entity_id, name, gender, gender_source, position, dated, thesis_year, thesis_title,
         thesis_university, n_supervised, first_supervised, last_supervised, family_theses) |>
  arrange(position, name, entity_id)

# All the students ----

# One row per supervisor and student; a student with several theses under the same supervisor
# (3e cycle, then État) has one row, with the theses on separate lines. The records of a same
# thesis sometimes give two identifiers to its author: same thesis and same name, one student
student_names <- individuals |>
  transmute(to = entity_id,
            name = str_squish(paste(coalesce(entity_firstname, ""), entity_name)),
            name_key = str_to_lower(stri_trans_general(name, "Latin-ASCII")),
            gender_source = case_when(!is.na(gender) ~ "IdRef",
                                      !is.na(gender_expanded) ~ "first name"),
            gender = coalesce(gender_expanded, "unknown"))

students <- persons_theses |>
  filter(entity_role == "supervisor", entity_id %in% nodes$entity_id) |>
  select(thesis, from = entity_id) |>
  inner_join(persons_theses |>
               filter(entity_role %in% c("author", "coauthor")) |>
               distinct(thesis, to = entity_id, year, title),
             by = "thesis", relationship = "many-to-many") |>
  filter(from != to) |>
  left_join(student_names, by = "to") |>
  arrange(from, year, !to %in% nodes$entity_id, str_detect(to, "^temp")) |>
  distinct(from, thesis, name_key, .keep_all = TRUE) |>
  summarise(year = dplyr::first(year),
            theses = str_flatten(str_c(str_trunc(coalesce(title, "Untitled"), 200), " (", coalesce(as.character(year), "unknown year"), ")"), "\n"),
            n_theses = n(),
            .by = c(from, to, name, gender, gender_source))

# Checks ----

if (anyNA(students$name) || !all(nodes$entity_id %in% students$from)) {
  cli_abort("Students without a name, or supervisors without students: see {.code students}.")
}

early_supervisors <- nodes |> filter(thesis_year >= first_supervised)
cli_alert_info("{nrow(early_supervisors)} people supervised before defending their own thesis: see {.code early_supervisors}.")
if (anyNA(nodes$name) || anyNA(nodes$position) || anyDuplicated(nodes$entity_id)) {
  cli_abort("Nodes without a name or a position, or duplicated: see {.code nodes}.")
}
# Those who supervised before their own thesis may come after a student (Le Moigne, 1979)
backwards <- links |>
  filter(main, !from %in% early_supervisors$entity_id) |>
  left_join(select(nodes, from = entity_id, from_position = position), by = "from") |>
  left_join(select(nodes, to = entity_id, to_position = position), by = "to") |>
  filter(to_position <= from_position)
if (nrow(backwards) > 0) {
  cli_abort("{nrow(backwards)} student{?s} placed before their supervisor: see {.code backwards}.")
}

# Outputs ----

write_parquet(nodes, here(genealogy_path, "nodes.parquet"))
write_parquet(links, here(genealogy_path, "links.parquet"))
write_parquet(students, here(genealogy_path, "students.parquet"))

# In the JSON, the links give the row of the person in nodes, counted from 0
list(
  nodes = nodes,
  links = links |> transmute(from = match(from, nodes$entity_id) - 1,
                             to = match(to, nodes$entity_id) - 1,
                             main)
) |>
  write_json(here("genealogy", "genealogy.json"),
             dataframe = "columns", na = "null", auto_unbox = TRUE)

# node: row of the student in nodes if they became a supervisor
students |>
  transmute(from = match(from, nodes$entity_id) - 1,
            node = match(to, nodes$entity_id) - 1,
            name, gender, gender_source, year, theses) |>
  write_json(here("genealogy", "students.json"),
             dataframe = "columns", na = "null", auto_unbox = TRUE)

cli_alert_success("{nrow(nodes)} supervisors, {nrow(links)} links, {nrow(family_theses)} families.")

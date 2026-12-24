# Names, colours and helpers shared by index.qmd and the scripts of this post

pacman::p_load(here, tidyverse, arrow, scales, ggalluvial, patchwork)
website_data_path <- here(data_path, "website_data", "belgium_france")
post_path <- here("application", "belgium_france")

country_colours <- c("France" = "#0072B2", "Belgium" = "#E69F00")
# Not the colours of the countries, so that blue always means France in this post
language_colours <- c("French-speaking" = "#009E73", "Dutch-speaking" = "grey65")

# Short name of a university. A university and its predecessors or successors have the same
# short name, because the persons counted here often worked in both.
short_university <- function(x) {
  case_when(
    str_detect(x, "catholique de Louvain") ~ "UCLouvain",
    str_detect(x, "Katholieke Universiteit Leuven") ~ "KU Leuven",
    str_detect(x, "libre de Bruxelles") ~ "ULB",
    str_detect(x, "Vrije universiteit") ~ "VUB",
    str_detect(x, "Universiteit Gent") ~ "Ghent",
    str_detect(x, "Antwerpen") ~ "Antwerp",
    str_detect(x, "Université de Liège") ~ "Liège",
    str_detect(x, "Université de Namur") ~ "Namur",
    str_detect(x, "catholiques de Mons|Saint-Louis") ~ "UCLouvain", # FUCaM and Saint-Louis, merged into UCLouvain (2011, 2023)
    str_detect(x, "Paris 1 Panth") ~ "Paris 1",
    str_detect(x, "Paris Nanterre") ~ "Paris Nanterre",
    str_detect(x, "hautes études en sciences sociales") ~ "EHESS",
    str_detect(x, "Aix-Marseille") ~ "Aix-Marseille",
    str_detect(x, "Toulouse") ~ "Toulouse",
    str_detect(x, "Lille") ~ "Lille",
    .default = "Other universities"
  )
}
pct <- \(x) percent(x, accuracy = 1)
theme_post <- function(base_size = 16) {
  theme_minimal(base_size = base_size) +
    theme(panel.grid.minor = element_blank(), legend.position = "top", legend.justification = "left",
          strip.text = element_text(face = "bold", hjust = 0, size = rel(1)))
}

# Definitions, colours and helpers shared by index.qmd and the scripts of this post

pacman::p_load(here, tidyverse, arrow, scales, patchwork, ggiraph)
website_data_path <- here(data_path, "website_data", "belgium_frontier")
post_path <- here("application", "belgium_frontier")

# The definitions compared, from the widest to the narrowest source of evidence
definition_levels <- c("Wide net", "Score of at least 0.9", "No rule against", "Faculty of economics")
definition_colours <- c("Wide net" = "grey45", "Score of at least 0.9" = "#0072B2",
                        "No rule against" = "#D55E00", "Faculty of economics" = "#009E73")
# Classes of the score, from the core to the border: dark to light blue
class_levels <- c("0.9 and more", "0.5 to 0.9", "0.01 to 0.5", "Below 0.01")
class_colours <- c("0.9 and more" = "#08306B", "0.5 to 0.9" = "#4292C6", "0.01 to 0.5" = "#F4A582", "Below 0.01" = "#B2182B")

read_corpus <- function() {
  read_parquet(here(website_data_path, "corpus.parquet")) %>%
    mutate(
      core = score >= 0.9, no_rule = n_rules_failed == 0, in_faculty = str_starts(faculty, "Economics \\(alone"),
      score_class = cut(score, c(-Inf, 0.01, 0.5, 0.9, Inf), labels = rev(class_levels), right = FALSE) %>% factor(class_levels),
      period = floor(year / 5) * 5,
      era = cut(year, c(0, 1989, 1999, 2009, 2019, 2030), labels = c("Before 1990", "1990s", "2000s", "2010s", "2020s"))
    )
}
# Is the faculty one of economics? NA when the repository gives none, or one that mixes economics with social sciences
known_faculty <- \(faculty) case_when(str_starts(faculty, "Economics \\(alone") ~ TRUE, faculty == "Another field" ~ FALSE)
# One line per thesis and definition that keeps it
by_definition <- function(theses) {
  bind_rows(
    "Wide net" = theses,
    "Score of at least 0.9" = filter(theses, core),
    "No rule against" = filter(theses, no_rule),
    "Faculty of economics" = filter(theses, in_faculty),
    .id = "definition"
  ) %>% mutate(definition = factor(definition, definition_levels))
}

theme_frontier <- function(base_size = 14) {
  theme_minimal(base_size = base_size) +
    theme(panel.grid.minor = element_blank(), legend.position = "top", legend.justification = "left",
          strip.text = element_text(face = "bold", hjust = 0), plot.title.position = "plot",
          plot.caption = element_text(colour = "grey40", hjust = 0, size = rel(0.75)), plot.caption.position = "plot",
          plot.title = element_text(face = "bold", size = rel(1)))
}
pct <- \(x) percent(x, accuracy = 1)
source_caption <- "Source: Becoming Economists, Belgian database."

# Image of the post in the list of applications: the map of the theses, by country
# Input : website_data/americanization/map_2d.parquet, corpus.parquet
# Output: application/americanization/preview.png

source(here::here("paths_and_packages.R"))
library(arrow)
website_data_path <- here(data_path, "website_data", "americanization")

set.seed(1)
preview <- read_parquet(here(website_data_path, "map_2d.parquet")) %>%
  filter(repulsion == "medium") %>%
  inner_join(read_parquet(here(website_data_path, "corpus.parquet")), by = "thesis_id") %>%
  slice_sample(prop = 1) %>%
  ggplot(aes(x, y, colour = country)) +
  geom_point(size = 0.15, alpha = 0.5) +
  scale_colour_manual(values = c("France" = "#0072B2", "United States" = "#D55E00"), guide = "none") +
  coord_equal() +
  theme_void()
ggsave(here("application", "americanization", "preview.png"), preview, width = 8, height = 5.5, dpi = 150, bg = "white")

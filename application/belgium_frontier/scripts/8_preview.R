# Image of the post in the list of applications: the map of the titles, by class of score
# Input : corpus.parquet, map_2d.parquet
# Output: application/belgium_frontier/preview.png

source(here::here("paths_and_packages.R"))
source(here("application", "belgium_frontier", "functions.R"))
set.seed(1)
preview <- read_corpus() %>%
  inner_join(read_parquet(here(website_data_path, "map_2d.parquet")), by = "thesis_id") %>%
  slice_sample(prop = 1) %>%
  ggplot(aes(x, y, colour = score_class)) + geom_point(size = 0.9, alpha = 0.7) +
  scale_colour_manual(values = class_colours, guide = "none") + theme_void()
ggsave(here(post_path, "preview.png"), preview, width = 8, height = 5.5, dpi = 150, bg = "white")

# Image of the post in the list of applications: the flows between universities, without text
# Input : crossings.parquet ; Output: application/belgium_france/preview.png

source(here::here("paths_and_packages.R"))
source(here("application", "belgium_france", "functions.R"))
preview <- read_parquet(here(website_data_path, "crossings.parquet")) %>%
  ggplot(aes(axis1 = fct_infreq(trained_at), axis2 = fct_infreq(main))) +
  geom_alluvium(aes(fill = from), alpha = 0.7, width = 0.06) + geom_stratum(width = 0.06, fill = "grey25", colour = "white") +
  facet_wrap(~from, scales = "free_y") +
  scale_fill_manual(values = country_colours, guide = "none") + theme_void() + theme(strip.text = element_blank())
ggsave(here(post_path, "preview.png"), preview, width = 8, height = 5.5, dpi = 150, bg = "white")

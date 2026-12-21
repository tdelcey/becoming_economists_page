# When did each country study each topic?
#
# For each topic k and country c, the mean date of the topic since 1950:
#   date = sum_d(d * p_d) / sum_d(p_d), with p_d the share of the topic among the theses of
#   the country in decade d (middle of the decade).
# Topics of the fine level. Only the topics of type "subject", and shares among these theses: otherwise, the decline
# of the French theses about places and the growth of the American titles that only name a
# field would make every French subject look later.
# Shares, and not numbers of theses: the mean date does not depend on the growth of the
# number of theses. Difference between the two countries > 0: France studied it later.
# Standard error: delta method, with the binomial variance of each share.
#
# Input : website_data/americanization/corpus.parquet, doc_topic.parquet; topic_labels.csv
# Output: website_data/americanization/topic_dates.parquet
#         (topic, label; for each country n, date, se; delay of France and its se)
#         website_data/americanization/topic_shares.parquet
#         (country, decade, middle, topic, label, n, share p among the subjects)

source(here::here("paths_and_packages.R"))
library(arrow)
website_data_path <- here(data_path, "website_data", "americanization")

topic_shares <- read_parquet(here(website_data_path, "corpus.parquet")) %>%
  inner_join(read_parquet(here(website_data_path, "doc_topic.parquet")), by = "thesis_id") %>%
  inner_join(read_csv(here("application", "americanization", "topic_labels.csv"), show_col_types = FALSE) %>%
               filter(level == "fine"),
             by = c("fine" = "topic")) %>%
  filter(year >= 1950, type == "subject") %>%
  # middle of the decade; the last one is 2020-2025
  mutate(decade = floor(year / 10) * 10, middle = if_else(decade == 2020, 2022.5, decade + 4.5)) %>%
  count(country, decade, middle, topic = fine, label) %>%
  complete(country, nesting(decade, middle), nesting(topic, label), fill = list(n = 0)) %>%
  mutate(total = sum(n), p = n / total, variance = p * (1 - p) / total, .by = c(country, middle))

topic_dates <- topic_shares %>%
  summarise(date = sum(middle * p) / sum(p),
            se = sqrt(sum((middle - date)^2 * variance)) / sum(p),
            n = sum(n), .by = c(country, topic, label)) %>%
  mutate(country = if_else(country == "France", "fr", "us")) %>%
  pivot_wider(names_from = country, values_from = c(n, date, se)) %>%
  mutate(delay = date_fr - date_us, delay_se = sqrt(se_fr^2 + se_us^2))

write_parquet(topic_shares, here(website_data_path, "topic_shares.parquet"))
write_parquet(topic_dates, here(website_data_path, "topic_dates.parquet"))
cli_alert_success("{nrow(topic_dates)} topics.")

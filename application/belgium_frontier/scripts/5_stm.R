# Check with another method: a structural topic model (STM) on the words of the same titles
#
# The STM knows only the words of the titles, not their meaning from a language model, and a title
# can mix several topics. If the main result (how far the topics separate economics from its
# neighbours) is the same with both, it does not come from the vectors.
# The model is given the year only, not the score: the score is compared with the topics afterwards.
#
# Input : corpus.parquet, topic_titles.parquet; stopwords.txt
# Output: stm.rds (list: model, thesis_id, theta), stm_topics.parquet (k, topic, words)

source(here::here("paths_and_packages.R"))
pacman::p_load(arrow, stm, quanteda)
website_data_path <- here(data_path, "website_data", "belgium_frontier")
stop_words <- read_lines(here("application", "belgium_frontier", "scripts", "stopwords.txt"))

texts <- read_parquet(here(website_data_path, "topic_titles.parquet")) %>%
  inner_join(read_parquet(here(website_data_path, "corpus.parquet")) %>% select(thesis_id, year), by = "thesis_id") %>%
  filter(!is.na(year))
words <- corpus(texts, text_field = "topic_title", docid_field = "thesis_id") %>%
  tokens(remove_punct = TRUE, remove_numbers = TRUE, remove_symbols = TRUE, split_hyphens = TRUE) %>%
  tokens_tolower() %>% tokens_remove(c(stop_words, stopwords("en")), min_nchar = 3) %>% tokens_wordstem("en") %>%
  dfm() %>% dfm_trim(min_docfreq = 5) %>% dfm_subset(ntoken(.) >= 2)
input <- convert(words, to = "stm", docvars = docvars(words))
cli_alert_info("{length(input$documents)} titles, {length(input$vocab)} words")

models <- map(c(20, 35, 50), \(k) stm(input$documents, input$vocab, K = k, prevalence = ~ s(year), data = input$meta,
                                      init.type = "Spectral", max.em.its = 60, seed = 42, verbose = FALSE)) %>%
  set_names(c(20, 35, 50))
saveRDS(list(thesis_id = names(input$documents), theta = map(models, "theta")), here(website_data_path, "stm.rds"))
imap(models, \(m, k) tibble(k = as.integer(k), topic = seq_len(as.integer(k)), words = apply(labelTopics(m, n = 8)$frex, 1, str_c, collapse = ", "))) %>%
  list_rbind() %>% write_parquet(here(website_data_path, "stm_topics.parquet"))
cli_alert_success("STM fitted with 20, 35 and 50 topics.")

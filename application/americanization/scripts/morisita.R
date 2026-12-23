# Morisita's index of overlap between two sets of theses, and its jackknife standard error
# a, b: numbers of theses of each set in each topic (same order of the topics)
# Used by 8_topic_overlap.R (values by decade) and by index.qmd (moving window)

morisita <- function(a, b) {
  same_topic <- function(x) sum(x * (x - 1)) / (sum(x) * (sum(x) - 1))
  2 * sum(a * b) / ((same_topic(a) + same_topic(b)) * sum(a) * sum(b))
}
# Jackknife: all the theses of a topic give the same value when they are left out
jackknife_variance <- function(x, index) {
  topics <- which(x > 0)
  without_one <- map_dbl(topics, \(k) index(replace(x, k, x[k] - 1)))
  center <- weighted.mean(without_one, x[topics])
  (sum(x) - 1) / sum(x) * sum(x[topics] * (without_one - center)^2)
}
overlap_table <- function(a, b) {
  if (anyNA(c(a, b)) || min(sum(a), sum(b)) < 2) return(tibble(overlap = NA_real_, se = NA_real_))
  tibble(overlap = morisita(a, b),
         se = sqrt(jackknife_variance(a, \(x) morisita(x, b)) + jackknife_variance(b, \(x) morisita(a, x))))
}

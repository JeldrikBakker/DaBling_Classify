# scripts/archive/gen_learning_curve_fig.R -- Task 07 point 8: render reports/figures/learning_curve.png
# from data/processed/learning_curve.parquet. x = training records (log10), y = top-1 and top-10,
# one line per method, with M2a_full_maxcode (label-free) as a horizontal reference line.
suppressMessages({library(arrow); library(data.table); library(jsonlite); library(ggplot2)})
root <- getwd()
while (!file.exists(file.path(root, "renv.lock")) && dirname(root) != root) root <- dirname(root)
setwd(root)
res <- as.data.table(read_parquet("data/processed/learning_curve.parquet"))
ref <- fromJSON("runs/learning_curve.json")$m2a_full_reference

long <- rbindlist(list(
  res[, .(method, n_train, metric = "top-1",  value = top1,  lo = top1_lo,  hi = top1_hi)],
  res[, .(method, n_train, metric = "top-10", value = top10, lo = top10_lo, hi = top10_hi)]))
long[, series := paste(method, metric)]
refdf <- data.table(metric = c("top-1","top-10"), y = c(ref$top1, ref$top10))

p <- ggplot(long, aes(n_train, value, colour = method, linetype = metric)) +
  geom_hline(data = refdf, aes(yintercept = y, linetype = metric),
             colour = "grey40", linewidth = 0.4) +
  geom_ribbon(aes(ymin = lo, ymax = hi, fill = method), alpha = 0.12, colour = NA) +
  geom_line(linewidth = 0.7) + geom_point(size = 1.6) +
  scale_x_log10(breaks = res[, sort(unique(n_train))],
                labels = function(x) format(x, big.mark = ",", scientific = FALSE)) +
  labs(x = "training records (log scale)", y = "weighted accuracy",
       colour = "method", fill = "method", linetype = "metric",
       title = "Learning curve: M3 (fastText) and M0b (logreg) vs labelled training size",
       subtitle = "grey lines = M2a_full_maxcode (label-free) top-1 and top-10 reference") +
  theme_minimal(base_size = 11)
dir.create("reports/figures", showWarnings = FALSE, recursive = TRUE)
ggsave("reports/figures/learning_curve.png", p, width = 8, height = 5, dpi = 130)
cat("wrote reports/figures/learning_curve.png\n")
